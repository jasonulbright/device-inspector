#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The test builds a dummy credential.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $strModuleFolder = Join-Path -Path $strRepositoryPath -ChildPath 'Module'
    $script:strModuleFile = Join-Path -Path $strModuleFolder -ChildPath 'DeviceInspectorCommon.psm1'
    $script:strScriptFile = Join-Path -Path $strRepositoryPath -ChildPath 'Invoke-DeviceInspector.ps1'
    Import-Module -Name (Join-Path -Path $strModuleFolder -ChildPath 'DeviceInspectorCommon.psd1') -Force
    . (Join-Path -Path $PSScriptRoot -ChildPath 'CMStubs.ps1')
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
    Remove-CMTestStub
}

Describe 'Read-only guarantee' {
    It 'calls no command that changes state' {
        # Arrange
        $arrForbidden = @(
            'Set-CimInstance', 'New-CimInstance', 'Remove-CimInstance',
            'Invoke-WmiMethod', 'Set-WmiInstance', 'Remove-WmiObject',
            'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'Remove-Item',
            'Set-Content', 'Add-Content', 'Out-File', 'New-Item', 'Copy-Item', 'Move-Item',
            'Set-Service', 'Start-Service', 'Stop-Service', 'Restart-Service',
            'Start-Process', 'Stop-Process', 'Restart-Computer', 'Stop-Computer',
            'Enable-PSRemoting', 'Set-Item', 'Clear-Content'
        )
        # Act
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strModuleFile, [ref]$null, [ref]$null)
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ } | Sort-Object -Unique)
        # Assert
        $arrCommand.Count | Should -BeGreaterThan 0
        @($arrCommand | Where-Object { $arrForbidden -contains $_ }) | Should -BeNullOrEmpty
    }

    It 'calls one CIM method only, the read of the restart state' {
        # Invoke-CimMethod can change state, so the one allowed call names its class and method as literals.
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strModuleFile, [ref]$null, [ref]$null)
        $arrCall = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] -and $objNode.GetCommandName() -eq 'Invoke-CimMethod' }, $true))
        $arrCall.Count | Should -Be 1
        $arrCall[0].Extent.Text | Should -BeExactly "Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'"
    }

    It 'sends only SELECT queries through the site query function' {
        InModuleScope DeviceInspectorCommon {
            { Invoke-SiteQuery -Query 'DELETE FROM SMS_R_System' } | Should -Throw
            { Invoke-SiteQuery -Query "UPDATE SMS_R_System SET Name='a'" } | Should -Throw
        }
    }

    It 'sends a SELECT query with Invoke-CMWmiQuery' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CMWmiQuery { 'row' }
            $arrRow = @(Invoke-SiteQuery -Query 'SELECT Name FROM SMS_R_System')
            $arrRow | Should -Be @('row')
            Should -Invoke Invoke-CMWmiQuery -Times 1 -Exactly -ParameterFilter { $Query -eq 'SELECT Name FROM SMS_R_System' }
        }
    }

    It 'reads the site with no CIM command' {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strModuleFile, [ref]$null, [ref]$null)
        $arrFunction = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $objNode.Name -in @('Get-SiteFact', 'Invoke-SiteQuery', 'Connect-InspectorSite', 'Get-DeviceInspection') }, $true))
        $arrFunction.Count | Should -Be 4
        foreach ($objFunction in $arrFunction) {
            $arrCommand = @($objFunction.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrCommand | Where-Object { $_ -match 'Cim|Wmi' -and $_ -ne 'Invoke-CMWmiQuery' }) | Should -BeNullOrEmpty -Because $objFunction.Name
        }
    }
}

Describe 'ConvertTo-InspectionTimestamp' {
    It 'returns an ISO 8601 UTC string' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-InspectionTimestamp -Value ([datetime]::SpecifyKind([datetime]'2026-11-05T10:00:00', 'Utc')) | Should -Be '2026-11-05T10:00:00Z'
        }
    }

    It 'returns $null for $null' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-InspectionTimestamp -Value $null | Should -BeNullOrEmpty
        }
    }

    It 'reads a value without a zone as UTC, as the site cmdlets return the inventory dates' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-InspectionTimestamp -Value ([datetime]::SpecifyKind([datetime]'2026-11-05T17:41:51', 'Unspecified')) | Should -Be '2026-11-05T17:41:51Z'
        }
    }
}

Describe 'ConvertTo-InspectionDeploymentTime' {
    It 'writes a deadline without a zone as the local time that the site stores' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-InspectionDeploymentTime -Value ([datetime]::SpecifyKind([datetime]'2026-12-04T17:00:00', 'Unspecified')) | Should -Be '2026-12-04T17:00:00'
        }
    }

    It 'writes a value with a zone as UTC' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-InspectionDeploymentTime -Value ([datetime]::SpecifyKind([datetime]'2026-12-04T17:00:00', 'Utc')) | Should -Be '2026-12-04T17:00:00Z'
            ConvertTo-InspectionDeploymentTime -Value $null | Should -BeNullOrEmpty
        }
    }
}

Describe 'Deployment name mapping' {
    It 'maps known feature types' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-DeploymentTypeName -FeatureType 1 | Should -Be 'Application'
            ConvertTo-DeploymentTypeName -FeatureType 5 | Should -Be 'Software update'
            ConvertTo-DeploymentTypeName -FeatureType 7 | Should -Be 'Task sequence'
        }
    }

    It 'maps an unknown feature type' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-DeploymentTypeName -FeatureType 99 | Should -Be 'Other (99)'
        }
    }

    It 'maps known and unknown intents' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-DeploymentIntentName -DeploymentIntent 1 | Should -Be 'Required'
            ConvertTo-DeploymentIntentName -DeploymentIntent 2 | Should -Be 'Available'
            ConvertTo-DeploymentIntentName -DeploymentIntent 9 | Should -Be 'Other (9)'
        }
    }
}

Describe 'Select-ListedEntry' {
    It 'limits the list and counts the rest' {
        InModuleScope DeviceInspectorCommon {
            $arrShown = @(Select-ListedEntry -Entry @('a', 'b', 'c') -Maximum 2)
            $arrShown.Count | Should -Be 3
            $arrShown[0] | Should -Be 'a'
            $arrShown[2] | Should -BeLike '*1 more*'
        }
    }

    It 'shows (none) for an empty list' {
        InModuleScope DeviceInspectorCommon {
            $arrShown = @(Select-ListedEntry -Entry @() -Maximum 5)
            $arrShown.Count | Should -Be 1
            $arrShown[0] | Should -Be '  (none)'
        }
    }
}

Describe 'Get-SiteFact' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDevice {
                [pscustomobject]@{ ResourceID = 16777221; Name = 'WS01'; IsClient = $true; ClientVersion = '5.00.9146.1009'; IsActive = $true; DeviceOS = 'Microsoft Windows NT Workstation 10.0'; LastLogonUser = 'user'; LastHardwareScan = [datetime]::SpecifyKind([datetime]'2026-11-02T19:50:00', 'Utc') }
            }
            Mock Invoke-SiteQuery {
                switch -Wildcard ($Query) {
                    '*FROM SMS_G_System_ADD_REMOVE_PROGRAMS_64*' {
                        [pscustomobject]@{ DisplayName = '7-Zip'; Version = '26.03'; Publisher = 'Igor Pavlov' }
                    }
                    '*FROM SMS_G_System_ADD_REMOVE_PROGRAMS *' {
                        [pscustomobject]@{ DisplayName = 'Edge'; Version = '1'; Publisher = 'MS' }
                        [pscustomobject]@{ DisplayName = ''; Version = '1'; Publisher = 'MS' }
                    }
                    '*SMS_FullCollectionMembership*' {
                        [pscustomobject]@{ CollectionID = 'SMS00001'; IsDirect = $false }
                        [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true }
                        [pscustomobject]@{ CollectionID = "bad'id" }
                    }
                    '*FROM SMS_Collection WHERE CollectionID IN*' {
                        [pscustomobject]@{ CollectionID = 'SMS00001'; Name = 'All Systems' }
                        [pscustomobject]@{ CollectionID = 'XYZ0001F'; Name = 'Pilot' }
                    }
                    '*FROM SMS_DeploymentSummary*' {
                    [pscustomobject]@{ DeploymentID = 'D1'; CollectionID = 'XYZ0001F'; CollectionName = 'Pilot'; SoftwareName = 'Example App'; FeatureType = 1; DeploymentIntent = 2; EnforcementDeadline = [datetime]::SpecifyKind([datetime]'2026-12-04T17:00:00', 'Unspecified') }
                    [pscustomobject]@{ DeploymentID = 'D2'; CollectionID = 'OTHER001'; CollectionName = 'Other'; SoftwareName = 'Deployment to another collection'; FeatureType = 1; DeploymentIntent = 2; EnforcementDeadline = $null }
                    }
                    '*FROM SMS_SoftwareUpdate*' {
                    [pscustomobject]@{ CI_ID = 101; ArticleID = '5001'; LocalizedDisplayName = 'Update B'; Severity = 8; IsExpired = $false; IsSuperseded = $true }
                    [pscustomobject]@{ CI_ID = 102; ArticleID = '5002'; LocalizedDisplayName = 'Update A expired'; Severity = 10; IsExpired = $true; IsSuperseded = $false }
                    [pscustomobject]@{ CI_ID = 999; ArticleID = '5999'; LocalizedDisplayName = 'Not needed by the device'; Severity = 10; IsExpired = $false; IsSuperseded = $false }
                    }
                    '*SMS_UpdateComplianceStatus*' {
                        [pscustomobject]@{ CI_ID = 101; Status = 2 }
                        [pscustomobject]@{ CI_ID = 102; Status = 2 }
                    }
                    '*SMS_G_System_WORKSTATION_STATUS*' {
                        [pscustomobject]@{ LastHardwareScan = [datetime]'2026-11-10T19:22:32' }
                    }
                }
            }
            Mock Get-CMDeployment { }
            Mock Get-CMSoftwareUpdate { }
        }
    }

    It 'builds the site facts' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.Found | Should -BeTrue
            $objSite.ResourceId | Should -Be 16777221
            $objSite.ClientInstalled | Should -BeTrue
            $objSite.ClientVersion | Should -Be '5.00.9146.1009'
            $objSite.Active | Should -BeTrue
            $objSite.OperatingSystem | Should -Be 'Microsoft Windows NT Workstation 10.0'
            $objSite.LastLogonUserName | Should -Be 'user'
            $objSite.LastHardwareInventory | Should -Be '2026-11-02T19:50:00Z'
            @($objSite.InstalledApplications).Count | Should -Be 2
            @($objSite.Collections).Count | Should -Be 2
            @($objSite.Collections | Where-Object { $_.CollectionId -eq 'SMS00001' })[0].Name | Should -Be 'All Systems'
            @($objSite.Deployments).Count | Should -Be 1
            $objSite.Deployments[0].Type | Should -Be 'Application'
            $objSite.Deployments[0].Intent | Should -Be 'Available'
            $objSite.Deployments[0].EnforcementDeadline | Should -Be '2026-12-04T17:00:00'
            @($objSite.RequiredUpdates).Count | Should -Be 1
            $objSite.RequiredUpdates[0].Title | Should -Be 'Update B'
            $objSite.RequiredUpdates[0].Severity | Should -Be 'Important'
            $objSite.RequiredUpdates[0].IsSuperseded | Should -BeTrue
            $listProblem.Count | Should -Be 0
        }
    }

    It 'keeps the hardware scan time of the site as the local clock time of the client' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.HardwareScanClientTime | Should -Be '2026-11-10T19:22:32'
            Should -Invoke Invoke-SiteQuery -ParameterFilter { $Query -eq 'SELECT LastHardwareScan FROM SMS_G_System_WORKSTATION_STATUS WHERE ResourceID = 16777221' }
        }
    }

    It 'reads the hardware scan time also from DMTF text with no zone' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { if ($Query -like '*WORKSTATION_STATUS*') { [pscustomobject]@{ LastHardwareScan = '20261110192232.000000+***' } } }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            (Get-SiteFact -ComputerName 'WS01' -Problems $listProblem).HardwareScanClientTime | Should -Be '2026-11-10T19:22:32'
        }
    }

    It 'does not shift the hardware scan time for a zone, a Kind or a DMTF offset' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            foreach ($objValue in @(
                    [datetime]::SpecifyKind([datetime]'2026-11-10T19:22:32', [System.DateTimeKind]::Utc),
                    [datetime]::SpecifyKind([datetime]'2026-11-10T19:22:32', [System.DateTimeKind]::Local),
                    '20261110192232.000000-240',
                    '20261110192232.000000+***')) {
                $script:objScanValue = $objValue
                Mock Invoke-SiteQuery { if ($Query -like '*WORKSTATION_STATUS*') { [pscustomobject]@{ LastHardwareScan = $script:objScanValue } } }
                (Get-SiteFact -ComputerName 'WS01' -Problems $listProblem).HardwareScanClientTime | Should -Be '2026-11-10T19:22:32'
            }
        }
    }

    It 'falls back to the Get-CMDevice value and records one problem when the class read throws' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { if ($Query -like '*WORKSTATION_STATUS*') { throw 'class read failed' } }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.LastHardwareInventorySource | Should -Be 'Get-CMDevice'
            $listProblem.Count | Should -Be 1
            $listProblem[0] | Should -Be 'Site last hardware inventory time: the read failed. The log file has the reason.'
            $listProblem[0] | Should -Not -BeLike '*class read failed*'
        }
    }

    It 'falls back to the Get-CMDevice value when the row has a null LastHardwareScan' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { if ($Query -like '*WORKSTATION_STATUS*') { [pscustomobject]@{ LastHardwareScan = $null } } }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.HardwareScanClientTime | Should -BeNullOrEmpty
            $objSite.LastHardwareInventorySource | Should -Be 'Get-CMDevice'
            $listProblem.Count | Should -Be 0
        }
    }

    It 'gives the source None when neither value exists' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { }
            Mock Get-CMDevice { [pscustomobject]@{ ResourceID = 16777221; Name = 'WS01'; IsClient = $true; ClientVersion = '1'; IsActive = $true; DeviceOS = 'os'; LastLogonUser = 'u'; LastHardwareScan = $null } }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.LastHardwareInventorySource | Should -Be 'None'
            (Get-SiteHardwareInventoryFact -Site $objSite).Value | Should -Be ''
        }
    }

    It 'names the scan time of the class as the source when the class has a row' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.LastHardwareInventorySource | Should -Be 'SMS_G_System_WORKSTATION_STATUS'
            $objSite.LastHardwareInventory | Should -Be '2026-11-02T19:50:00Z'
            Should -Invoke Invoke-SiteQuery -Times 1 -Exactly -ParameterFilter { $Query -like '*FROM SMS_G_System_WORKSTATION_STATUS *' }
        }
    }

    It 'falls back to the Get-CMDevice value when the class has no row' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.HardwareScanClientTime | Should -BeNullOrEmpty
            $objSite.LastHardwareInventorySource | Should -Be 'Get-CMDevice'
            $listProblem.Count | Should -Be 0
        }
    }

    It 'reads IsDirect of each membership as true, false or unknown' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            @($objSite.Collections | Where-Object CollectionId -eq 'XYZ0001F')[0].IsDirect | Should -BeTrue
            @($objSite.Collections | Where-Object CollectionId -eq 'SMS00001')[0].IsDirect | Should -BeFalse
            Should -Invoke Invoke-SiteQuery -ParameterFilter { $Query -eq 'SELECT CollectionID, IsDirect FROM SMS_FullCollectionMembership WHERE ResourceID = 16777221' }
            Mock Invoke-SiteQuery { if ($Query -like '*SMS_FullCollectionMembership*') { [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $null } } }
            $objUnknown = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $null -eq @($objUnknown.Collections)[0].IsDirect | Should -BeTrue
        }
    }

    It 'counts the rows of each application class and marks a failed class read' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.ApplicationReadComplete | Should -BeTrue
            $objSite.ApplicationRowsByClass.SMS_G_System_ADD_REMOVE_PROGRAMS | Should -Be 2
            $objSite.ApplicationRowsByClass.SMS_G_System_ADD_REMOVE_PROGRAMS_64 | Should -Be 1
            Mock Invoke-SiteQuery { if ($Query -like '*ADD_REMOVE_PROGRAMS_64*') { throw 'class missing' } }
            (Get-SiteFact -ComputerName 'WS01' -Problems $listProblem).ApplicationReadComplete | Should -BeFalse
        }
    }

    It 'reads the device record with Get-CMDevice by exact name' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            Should -Invoke Get-CMDevice -Times 1 -Exactly -ParameterFilter { $Name -eq 'WS01' -and $DisableWildcardHandling }
        }
    }

    It 'hides the cmdlet warning about the Name wildcard on the device lookup only' {
        # Pester drops common parameters from the mock filter, so the call is read from the source.
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strModuleFile, [ref]$null, [ref]$null)
        $arrWarningCall = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] -and @($objNode.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -eq 'WarningAction' }).Count -gt 0 }, $true))
        @($arrWarningCall | ForEach-Object { $_.GetCommandName() }) | Should -Not -Contain 'Get-CMDeviceCollection'
        $arrWarningCall = @($arrWarningCall | Where-Object { $_.GetCommandName() -eq 'Get-CMDevice' })
        $arrWarningCall.Count | Should -Be 1
        $arrElement = @($arrWarningCall[0].CommandElements)
        $intIndex = [array]::FindIndex($arrElement, [System.Predicate[object]] { param($objElement) $objElement -is [System.Management.Automation.Language.CommandParameterAst] -and $objElement.ParameterName -eq 'WarningAction' })
        $arrElement[$intIndex + 1].Extent.Text | Should -Be 'SilentlyContinue'
    }

    It 'shows no warning when the device lookup warns about the Name wildcard' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDevice {
                Write-Warning -Message 'The Name parameter has a wildcard.'
                [pscustomobject]@{ ResourceID = 1; IsClient = $true; ClientVersion = '1'; IsActive = $true; DeviceOS = 'x'; LastLogonUser = 'u'; LastHardwareScan = $null }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $arrWarning = @(Get-SiteFact -ComputerName 'WS01' -Problems $listProblem 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
            $arrWarning.Count | Should -Be 0
        }
    }

    It 'reads the collection names, the deployments and the updates with queries that name the collections and the update IDs, and never lists every collection of the site' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDeviceCollection { throw 'the per-collection cmdlet must not be used' }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            Should -Invoke Get-CMDeviceCollection -Times 0 -Exactly
            Should -Invoke Invoke-SiteQuery -Times 1 -Exactly -ParameterFilter { $Query -like '*FROM SMS_Collection WHERE CollectionID IN (''SMS00001'', ''XYZ0001F'')' }
            Should -Invoke Invoke-SiteQuery -Times 1 -Exactly -ParameterFilter { $Query -like '*FROM SMS_DeploymentSummary WHERE CollectionID IN (''SMS00001'', ''XYZ0001F'')' }
            Should -Invoke Invoke-SiteQuery -Times 1 -Exactly -ParameterFilter { $Query -like '*FROM SMS_SoftwareUpdate WHERE CI_ID IN (101, 102)' }
            Should -Invoke Get-CMDeployment -Times 0 -Exactly
            Should -Invoke Get-CMSoftwareUpdate -Times 0 -Exactly
        }
    }

    It 'knows the update state from any status row, and requires only the rows with status 2' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_UpdateComplianceStatus*') { [pscustomobject]@{ CI_ID = 101; Status = 3 } }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.HasUpdateState | Should -BeTrue
            @($objSite.RequiredUpdates).Count | Should -Be 0
            Mock Invoke-SiteQuery { }
            (Get-SiteFact -ComputerName 'WS01' -Problems $listProblem).HasUpdateState | Should -BeFalse
        }
    }

    It 'does not call the required list complete when the site gives no details for any required update' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_UpdateComplianceStatus*') { [pscustomobject]@{ CI_ID = 101; Status = 2 } }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.RequiredUpdatesRead | Should -BeFalse
            ($listProblem -join ' ') | Should -BeLike '*no details for the required updates*'
        }
    }

    It 'counts the required update IDs with no details when other IDs have details' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_UpdateComplianceStatus*') { 101, 102 | ForEach-Object { [pscustomobject]@{ CI_ID = $_; Status = 2 } } }
                if ($Query -like '*FROM SMS_SoftwareUpdate*') { [pscustomobject]@{ CI_ID = 101; ArticleID = '5000001'; LocalizedDisplayName = 'Update A'; Severity = 10; IsExpired = $false; IsSuperseded = $false } }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite.RequiredUpdatesRead | Should -BeTrue
            $objSite.UpdatesWithoutDetail | Should -Be 1
        }
    }

    It 'asks for the required updates in queries of 100 IDs' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_FullCollectionMembership*') { [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true } }
                if ($Query -like '*SMS_UpdateComplianceStatus*') { 1..230 | ForEach-Object { [pscustomobject]@{ CI_ID = $_; Status = 2 } } }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            Should -Invoke Invoke-SiteQuery -Times 3 -Exactly -ParameterFilter { $Query -like '*FROM SMS_SoftwareUpdate WHERE CI_ID IN (*' }
        }
    }

    It 'retries a transient fault of the deployment read and gives no problem' {
        InModuleScope DeviceInspectorCommon {
            $script:intHit = 0
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_FullCollectionMembership*') { [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true } }
                if ($Query -like '*FROM SMS_DeploymentSummary*') {
                    $script:intHit++
                    if ($script:intHit -eq 1) { throw 'The operation has timed out.' }
                    [pscustomobject]@{ DeploymentID = 'D1'; CollectionID = 'XYZ0001F'; CollectionName = 'Pilot'; SoftwareName = 'Example App'; FeatureType = 1; DeploymentIntent = 2; EnforcementDeadline = $null }
                }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            @($objSite.Deployments).Count | Should -Be 1
            @($listProblem | Where-Object { $_ -like 'Site deployments*' }).Count | Should -Be 0
            $script:intHit | Should -Be 2
        }
    }

    It 'uses a query for the reads that have no cmdlet and for the two reads that the site filters (deployments and required updates)' {        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            Should -Invoke Invoke-SiteQuery -Times 8 -Exactly
            Should -Invoke Invoke-SiteQuery -Times 1 -Exactly -ParameterFilter { $Query -like '*FROM SMS_G_System_WORKSTATION_STATUS *' }
            Should -Invoke Invoke-SiteQuery -Times 0 -Exactly -ParameterFilter { $Query -like '*SMS_R_System*' }
        }
    }

    It 'reports collection names that cannot be read as a problem and still lists the IDs' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { switch -Wildcard ($Query) { '*FROM SMS_Collection WHERE*' { throw 'name lookup failed' } '*SMS_FullCollectionMembership*' { [pscustomobject]@{ CollectionID = 'SMS00001'; IsDirect = $false }; [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true } } } }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            @($objSite.Collections).Count | Should -Be 2
            $objSite.Collections[0].Name | Should -BeNullOrEmpty
            @($listProblem | Where-Object { $_ -eq 'Site collection names: the read failed. The log file has the reason.' }).Count | Should -Be 1
        }
    }

    It 'drops collection ids that are not 8 letters or digits' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            $objSite = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem
            @($objSite.Collections | Where-Object { $_.CollectionId -like '*bad*' }).Count | Should -Be 0
        }
    }

    It 'returns Found false when the site has no such device' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDevice { }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'NOPE' -Problems $listProblem
            $objSite.Found | Should -BeFalse
            @($objSite.Collections).Count | Should -Be 0
        }
    }

    It 'uses the first record when several share the name, and says so' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDevice {
                [pscustomobject]@{ ResourceID = 1; IsClient = $false; ClientVersion = ''; IsActive = $false; DeviceOS = ''; LastLogonUser = ''; LastHardwareScan = $null }
                [pscustomobject]@{ ResourceID = 2; IsClient = $false; ClientVersion = ''; IsActive = $false; DeviceOS = ''; LastLogonUser = ''; LastHardwareScan = $null }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'DUP' -Problems $listProblem
            $objSite.ResourceId | Should -Be 1
            @($listProblem | Where-Object { $_ -like 'Site: 2 resource records share the name DUP*' }).Count | Should -Be 1
        }
    }

    It 'records a failed part and continues with the other parts' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery {
                if ($Query -like '*SMS_FullCollectionMembership*') {
                    throw 'membership failed'
                }
            }
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $objSite = Get-SiteFact -ComputerName 'A' -Problems $listProblem
            $objSite.Found | Should -BeTrue
            $objSite.ClientInstalled | Should -BeTrue
            @($listProblem | Where-Object { $_ -eq 'Site collection membership: the read failed. The log file has the reason.' }).Count | Should -Be 1
        }
    }

    It 'rejects a computer name with a quote' {
        InModuleScope DeviceInspectorCommon {
            $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
            { Get-SiteFact -ComputerName "a' OR 1=1 --" -Problems $listProblem } | Should -Throw
        }
    }
}

Describe 'Test-DeviceInspectorConsole' {
    It 'reports a missing console with a plain message' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { $null }
        $objCheck = Test-DeviceInspectorConsole
        $objCheck.Available | Should -BeFalse
        $objCheck.Message | Should -BeLike 'The Configuration Manager console is not installed on this computer.*'
        $objCheck.Message | Should -Not -Match 'Exception|Cannot|Import-Module'
    }

    It 'reports the module path when the console is installed' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        $objCheck = Test-DeviceInspectorConsole
        $objCheck.Available | Should -BeTrue
        $objCheck.Path | Should -Be 'C:\Console\bin\ConfigurationManager.psd1'
    }
}

Describe 'Connect-InspectorSite and Disconnect-InspectorSite' {
    It 'stops with the plain console message when the module is missing' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { $null }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { }
        { InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ' } } | Should -Throw 'The Configuration Manager console is not installed on this computer.*'
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 0 -Scope It
    }

    It 'creates the site drive, enters it and verifies the site' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { [pscustomobject]@{ Name = 'ConfigurationManager' } }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Get-CMSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
        $objConnection = InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ' }
        $objConnection.CreatedDrive | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 1 -Exactly -Scope It -ParameterFilter { $Name -eq 'XYZ' -and $PSProvider -eq 'CMSite' -and $Root -eq 'sms01' }
        Should -Invoke -ModuleName DeviceInspectorCommon Set-Location -Times 1 -Exactly -Scope It -ParameterFilter { $LiteralPath -eq 'XYZ:' }
    }

    It 'reports a plain message when the site cannot be opened' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { [pscustomobject]@{ Name = 'ConfigurationManager' } }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { throw 'RPC server is unavailable' }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        { InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ' } } | Should -Throw 'Cannot open site XYZ on sms01. Check the site code*The log file has the reason.'
    }

    It 'keeps the raw text out of the thrown message and puts it in the Data of the exception' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { [pscustomobject]@{ Name = 'ConfigurationManager' } }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { throw 'secret-boom-1' }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        $objCaught = InModuleScope DeviceInspectorCommon {
            try {
                Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ'
            } catch {
                [pscustomobject]@{ Message = $_.Exception.Message; RawText = [string]$_.Exception.Data['RawText'] }
            }
        }
        $objCaught.Message | Should -Not -BeLike '*secret-boom-1*'
        $objCaught.RawText | Should -Be 'secret-boom-1'
    }

    It 'removes the drive that it created when the site check fails, and keeps one that it did not create' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { [pscustomobject]@{ Name = 'ConfigurationManager' } }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Remove-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Get-CMSite { throw 'site not found' }
        { InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ' } } | Should -Throw 'Cannot open site XYZ on sms01.*The log file has the reason.'
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-PSDrive -Times 1 -Exactly -Scope It
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { [pscustomobject]@{ Name = 'XYZ'; Root = 'sms01' } }
        { InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ' } } | Should -Throw 'Cannot open site XYZ on sms01.*The log file has the reason.'
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-PSDrive -Times 1 -Exactly -Scope It
    }
    It 'goes back to the earlier folder and removes a drive that it created' {
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Remove-PSDrive { }
        InModuleScope DeviceInspectorCommon {
            Disconnect-InspectorSite -Connection ([pscustomobject]@{ SiteCode = 'XYZ'; SiteServer = 'sms01'; PreviousLocation = 'C:\Work'; CreatedDrive = $true })
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Set-Location -Times 1 -Exactly -Scope It -ParameterFilter { $LiteralPath -eq 'C:\Work' }
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-PSDrive -Times 1 -Exactly -Scope It
    }

    It 'keeps a drive that it did not create, and ignores a null connection' {
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Remove-PSDrive { }
        InModuleScope DeviceInspectorCommon {
            Disconnect-InspectorSite -Connection ([pscustomobject]@{ SiteCode = 'XYZ'; SiteServer = 'sms01'; PreviousLocation = 'C:\Work'; CreatedDrive = $false })
            Disconnect-InspectorSite -Connection $null
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-PSDrive -Times 0 -Scope It
    }
}

Describe 'Connect-InspectorSite with a credential' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { [pscustomobject]@{ Name = 'ConfigurationManager' } }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Remove-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Get-CMSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
        $script:objTestCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'u', (ConvertTo-SecureString -String 'p' -AsPlainText -Force)
    }

    It 'opens the site drive with no credential when the site server is this computer' {
        $objConnection = InModuleScope DeviceInspectorCommon -Parameters @{ Server = $env:COMPUTERNAME; Cred = $script:objTestCredential } {
            param ($Server, [System.Management.Automation.PSCredential]$Cred)
            Connect-InspectorSite -SiteServer $Server -SiteCode 'XYZ' -Credential $Cred
        }
        $objConnection.CreatedDrive | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 1 -Exactly -Scope It -ParameterFilter { $null -eq $Credential -and $Root -eq $env:COMPUTERNAME }
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 0 -Scope It -ParameterFilter { $null -ne $Credential }
    }

    It 'opens the site drive with no credential for localhost' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Cred = $script:objTestCredential } {
            param ([System.Management.Automation.PSCredential]$Cred)
            $null = Connect-InspectorSite -SiteServer 'localhost' -SiteCode 'XYZ' -Credential $Cred
        }
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 1 -Exactly -Scope It -ParameterFilter { $null -eq $Credential }
    }

    It 'says in one verbose line why the signed-in account is used' {
        $arrVerbose = @(InModuleScope DeviceInspectorCommon -Parameters @{ Server = $env:COMPUTERNAME; Cred = $script:objTestCredential } {
                param ($Server, [System.Management.Automation.PSCredential]$Cred)
                Connect-InspectorSite -SiteServer $Server -SiteCode 'XYZ' -Credential $Cred -Verbose 4>&1
            })
        @($arrVerbose | Where-Object { [string]$_ -eq 'The SMS Provider is this computer. Windows does not allow credentials for a local connection, so the signed-in account is used.' }).Count | Should -Be 1
    }

    It 'keeps the credential for a remote site server' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Cred = $script:objTestCredential } {
            param ([System.Management.Automation.PSCredential]$Cred)
            $null = Connect-InspectorSite -SiteServer 'sms01.example.com' -SiteCode 'XYZ' -Credential $Cred
        }
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 1 -Exactly -Scope It -ParameterFilter { $null -ne $Credential -and $Credential.UserName -eq 'u' -and $Root -eq 'sms01.example.com' }
    }

    It 'says why and what to do when Windows still refuses the credential for a local connection' {
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { throw 'User credentials cannot be used for local connections' }
        { InModuleScope DeviceInspectorCommon -Parameters @{ Cred = $script:objTestCredential } {
                param ([System.Management.Automation.PSCredential]$Cred)
                Connect-InspectorSite -SiteServer 'sms01.example.com' -SiteCode 'XYZ' -Credential $Cred
            } } | Should -Throw 'Cannot open site XYZ on sms01.example.com. The SMS Provider is this computer, and Windows does not allow credentials for a local connection.*The log file has the reason.'
    }
}

Describe 'Connect-InspectorSite and the import of the console module' {
    # A stand-in in the module scope answers as the import of the console module does for a second saved connection of one
    # site: an error of the import command, which ends the import only under -ErrorAction Stop.
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { 'C:\Console\bin\ConfigurationManager.psd1' }
        Mock -ModuleName DeviceInspectorCommon Get-Module { } -ParameterFilter { $Name -eq 'ConfigurationManager' }
        Mock -ModuleName DeviceInspectorCommon Get-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon New-PSDrive { }
        Mock -ModuleName DeviceInspectorCommon Set-Location { }
        Mock -ModuleName DeviceInspectorCommon Get-CMSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
        InModuleScope DeviceInspectorCommon {
            function script:Import-Module {
                [CmdletBinding()]
                param([Parameter()]$Name, [switch]$DisableNameChecking)
                $null = $Name, $DisableNameChecking
                $fault = New-Object -TypeName 'System.InvalidOperationException' -ArgumentList "A drive with the name 'XYZ' already exists."
                $PSCmdlet.WriteError((New-Object -TypeName 'System.Management.Automation.ErrorRecord' -ArgumentList $fault, 'DriveAlreadyExists', 'ResourceExists', $null))
            }
        }
    }
    AfterEach {
        InModuleScope DeviceInspectorCommon { Remove-Item -LiteralPath 'function:\Import-Module' -ErrorAction SilentlyContinue }
    }

    It 'opens the site when the import reports a drive that exists already' {
        Mock -ModuleName DeviceInspectorCommon Get-Command { 'loaded' } -ParameterFilter { $Name -eq 'Get-CMSite' }
        $objConnection = InModuleScope DeviceInspectorCommon {
            $ErrorActionPreference = 'Stop'
            Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ'
        }
        $objConnection.CreatedDrive | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 1 -Exactly -Scope It
    }

    It 'fails and keeps the import error when the import gives no cmdlets' {
        Mock -ModuleName DeviceInspectorCommon Get-Command { } -ParameterFilter { $Name -eq 'Get-CMSite' }
        $strReason = InModuleScope DeviceInspectorCommon {
            try {
                $null = Connect-InspectorSite -SiteServer 'sms01' -SiteCode 'XYZ'
            } catch {
                [string]$_.Exception.Data['RawText']
            }
        }
        $strReason | Should -BeLike '*did not load from C:\Console\bin\ConfigurationManager.psd1*already exists*'
        Should -Invoke -ModuleName DeviceInspectorCommon New-PSDrive -Times 0 -Exactly -Scope It
    }
}

Describe 'Test-InspectorLocalComputer' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-InspectorLocalIdentity {
            [pscustomobject]@{
                Name    = @('WS01', 'ws01.example.com')
                Address = @([System.Net.IPAddress]::Parse('10.0.0.5'), [System.Net.IPAddress]::Parse('fe80::1'))
            }
        }
    }

    It 'returns true for <Value>' -ForEach @(
        @{ Value = 'WS01' }
        @{ Value = 'ws01' }
        @{ Value = 'WS01.EXAMPLE.COM' }
        @{ Value = 'ws01.example.com' }
        @{ Value = 'ws01.example.com.' }
        @{ Value = 'localhost' }
        @{ Value = 'LOCALHOST' }
        @{ Value = '.' }
        @{ Value = ' ws01 ' }
        @{ Value = '10.0.0.5' }
        @{ Value = '127.0.0.1' }
        @{ Value = '::1' }
        @{ Value = 'fe80::1' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Value = $Value } {
            param ($Value)
            Test-InspectorLocalComputer -ComputerName $Value | Should -BeTrue
        }
    }

    It 'returns false for <Value>' -ForEach @(
        @{ Value = 'sms01' }
        @{ Value = 'sms01.example.com' }
        @{ Value = 'ws01.example.org' }
        @{ Value = 'ws011' }
        @{ Value = '10.0.0.6' }
        @{ Value = '' }
        @{ Value = '   ' }
        @{ Value = $null }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Value = $Value } {
            param ($Value)
            Test-InspectorLocalComputer -ComputerName $Value | Should -BeFalse
        }
    }
}

Describe 'Get-InspectorLocalIdentity' {
    It 'finds the name of the real computer' {
        InModuleScope DeviceInspectorCommon {
            Get-InspectorLocalIdentity | Select-Object -ExpandProperty Name | Should -Contain $env:COMPUTERNAME
        }
    }
}

Describe 'Get-DeviceInspection' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ'; SiteServer = 'sms01'; PreviousLocation = 'C:\'; CreatedDrive = $true } }
            Mock Disconnect-InspectorSite { }
            Mock Get-SiteFact { [pscustomobject]@{ Found = $true; ResourceId = 1; ClientInstalled = $true; ClientVersion = '1'; Active = $true; OperatingSystem = 'os'; LastLogonUserName = ''; LastHardwareInventory = $null; InstalledApplications = @(); Collections = @(); Deployments = @() } }
            Mock Get-DeviceFact { [pscustomobject]@{ Reachable = $true; OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @('Operating system: the read failed. The log file has the reason.'); ProblemDetail = @('Operating system: secret-boom-1') } }
        }
    }

    It 'combines site and device facts and prefixes device problems' {
        InModuleScope DeviceInspectorCommon {
            $objInspection = Get-DeviceInspection -ComputerName 'ws01.example.com' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objInspection.SiteCode | Should -Be 'XYZ'
            $objInspection.Site.Found | Should -BeTrue
            $objInspection.Device.Reachable | Should -BeTrue
            $objInspection.Problems | Should -Contain 'Device: Operating system: the read failed. The log file has the reason.'
            $objInspection.ProblemDetail | Should -Contain 'Device: Operating system: secret-boom-1'
            Should -Invoke Get-SiteFact -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'ws01' }
            Should -Invoke Connect-InspectorSite -Times 1 -Exactly -ParameterFilter { $SiteServer -eq 'sms01' -and $SiteCode -eq 'XYZ' }
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'skips the device with SkipDevice' {
        InModuleScope DeviceInspectorCommon {
            $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -SkipDevice
            $objInspection.Device | Should -BeNullOrEmpty
            Should -Invoke Get-DeviceFact -Times 0 -Exactly
        }
    }

    It 'skips the site without SiteServer' {
        InModuleScope DeviceInspectorCommon {
            $objInspection = Get-DeviceInspection -ComputerName 'WS01'
            $objInspection.Site | Should -BeNullOrEmpty
            $objInspection.SiteServer | Should -BeNullOrEmpty
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }

    It 'throws when there is nothing to inspect' {
        InModuleScope DeviceInspectorCommon {
            { Get-DeviceInspection -ComputerName 'WS01' -SkipDevice } | Should -Throw '*Nothing to inspect*'
        }
    }

    It 'throws when a site server has no site code' {
        InModuleScope DeviceInspectorCommon {
            { Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' } | Should -Throw '*SiteCode is required with SiteServer*'
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }

    It 'records a site connection failure and still inspects the device' {
        InModuleScope DeviceInspectorCommon {
            Mock Connect-InspectorSite { throw 'no route' }
            $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objInspection.Site | Should -BeNullOrEmpty
            $objInspection.Problems | Should -Contain 'Site: the read failed. The log file has the reason.'
            $objInspection.ProblemDetail | Should -Contain 'Site: no route'
            $objInspection.Device.Reachable | Should -BeTrue
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'shows the fixed message of Connect-InspectorSite and keeps its raw text in ProblemDetail' {
        InModuleScope DeviceInspectorCommon {
            Mock Connect-InspectorSite {
                $exceptionFixed = New-Object -TypeName 'System.InvalidOperationException' -ArgumentList 'Cannot open site XYZ on sms01. Check the site code and the SMS Provider name, and the account rights. The log file has the reason.'
                $exceptionFixed.Data['RawText'] = 'secret-boom-1'
                throw $exceptionFixed
            }
            $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -SkipDevice
            $objInspection.Problems | Should -Contain 'Site: Cannot open site XYZ on sms01. Check the site code and the SMS Provider name, and the account rights. The log file has the reason.'
            @($objInspection.Problems | Where-Object { $_ -like '*secret-boom-1*' }).Count | Should -Be 0
            $objInspection.ProblemDetail | Should -Contain 'Site: secret-boom-1'
        }
    }

    It 'has an empty ProblemDetail when nothing failed' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-DeviceFact { [pscustomobject]@{ Reachable = $true; OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @(); ProblemDetail = @() } }
            $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            @($objInspection.ProblemDetail).Count | Should -Be 0
            $objInspection.PSObject.Properties.Name | Should -Contain 'ProblemDetail'
        }
    }

    It 'records a device failure and keeps the site facts' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-DeviceFact { throw 'WinRM failed' }
            $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objInspection.Device | Should -BeNullOrEmpty
            $objInspection.Site.Found | Should -BeTrue
            $objInspection.Problems | Should -Contain 'Device: the read failed. The log file has the reason.'
            $objInspection.ProblemDetail | Should -Contain 'Device: WinRM failed'
        }
    }

    It 'reports a missing device record as a problem' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-SiteFact { [pscustomobject]@{ Found = $false } }
            $objInspection = Get-DeviceInspection -ComputerName 'NOPE' -SiteServer 'sms01' -SiteCode 'XYZ' -SkipDevice
            $objInspection.Problems | Should -Contain 'Site: no device named NOPE exists in site XYZ.'
        }
    }

    It 'rejects an invalid computer name' {
        { Get-DeviceInspection -ComputerName "bad name'" -SiteServer 'sms01' -SiteCode 'XYZ' } | Should -Throw
    }
}

Describe 'Get-DeviceFact' {
    It 'returns the remote result and passes the credential' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-Command {
                [pscustomobject]@{ OperatingSystem = 'os'; Client = 'client'; InstalledApplications = @('a'); ClientApplications = @(); Problems = @() }
            }
            $objCredential = New-Object -TypeName System.Management.Automation.PSCredential -ArgumentList 'u', (ConvertTo-SecureString -String 'p' -AsPlainText -Force)
            $objDevice = Get-DeviceFact -ComputerName 'WS01' -Credential $objCredential
            $objDevice.Reachable | Should -BeTrue
            $objDevice.OperatingSystem | Should -Be 'os'
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'WS01' -and $null -ne $Credential }
        }
    }

    It 'passes no credential when none is given' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-Command {
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @() }
            }
            $null = Get-DeviceFact -ComputerName 'WS01'
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $null -eq $Credential }
        }
    }

    It 'keeps UpdateId and ComplianceState of pending updates, and gives -1 when the device sent no state' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-Command {
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @(); PendingUpdates = @(
                        [pscustomobject]@{ Name = 'A'; ArticleId = '5001'; UpdateId = 'Site_X/SUM_1'; ComplianceState = 0; EvaluationState = 0; Deadline = $null }
                        [pscustomobject]@{ Name = 'B'; ArticleId = '5002'; EvaluationState = 1; Deadline = $null }
                    ) }
            }
            Mock Get-SuiteErrorText { '' }
            $arrUpdate = @((Get-DeviceFact -ComputerName 'WS01').PendingUpdates)
            $arrUpdate[0].UpdateId | Should -Be 'Site_X/SUM_1'
            $arrUpdate[0].ComplianceState | Should -Be 0
            $arrUpdate[1].UpdateId | Should -Be ''
            $arrUpdate[1].ComplianceState | Should -Be -1
        }
    }

    It 'gives each pending update the text of its error code, read outside the remote block' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-Command {
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @(); PendingUpdates = @(
                        [pscustomobject]@{ Name = 'A'; ArticleId = '5001'; EvaluationState = 13; ErrorCode = [long]2147944003; Deadline = $null }
                    ) }
            }
            Mock Get-SuiteErrorText { 'Fatal error during installation.' }
            @((Get-DeviceFact -ComputerName 'WS01').PendingUpdates)[0].ErrorText | Should -Be 'Fatal error during installation.'
            Should -Invoke Get-SuiteErrorText -Times 1 -Exactly -ParameterFilter { $Code -eq 2147944003 }
            Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $ScriptBlock.ToString() -notmatch 'Get-SuiteErrorText' }
        }
    }

    It 'runs a remote block that parses and holds no write verbs' {
        InModuleScope DeviceInspectorCommon {
            $script:scriptBlockSeen = $null
            Mock Invoke-Command {
                $script:scriptBlockSeen = $ScriptBlock
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @() }
            }
            $null = Get-DeviceFact -ComputerName 'WS01'
            $script:scriptBlockSeen | Should -BeOfType [scriptblock]
            $script:scriptBlockSeen.ToString() | Should -Not -Match '(Set|Remove|New|Start|Stop|Restart)-(Item|CimInstance|Service|ItemProperty)'
        }
    }

    It 'reads the uninstall keys of HKLM only, and keeps the view, the key name and the uninstall strings of each entry' {
        InModuleScope DeviceInspectorCommon {
            $script:scriptBlockSeen = $null
            Mock Invoke-Command {
                $script:scriptBlockSeen = $ScriptBlock
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @() }
            }
            $null = Get-DeviceFact -ComputerName 'WS01'
            $strBlock = $script:scriptBlockSeen.ToString()
            $strBlock | Should -Not -Match 'HKCU|HKU:|HKEY_CURRENT_USER|HKEY_USERS'
            $strBlock | Should -Match "View = '64-bit'.*?CurrentVersion\\Uninstall\\\*"
            $strBlock | Should -Match "View = '32-bit'.*?WOW6432Node"
            foreach ($strName in 'KeyName', 'View', 'UninstallString', 'QuietUninstallString', 'SystemComponent', 'WindowsInstaller') {
                $strBlock | Should -Match ('{0}\s+=' -f $strName) -Because $strName
            }
            $strBlock | Should -Not -Match 'Sort-Object -Property Name, Version -Unique'
        }
    }

    # Runs the read block of the device on the computer that runs the tests. The lab and CI only.
    It 'returns one entry for each uninstall key with a display name, and loses no key to a name and version match' {
        InModuleScope DeviceInspectorCommon {
            $script:scriptBlockSeen = $null
            Mock Invoke-Command {
                $script:scriptBlockSeen = $ScriptBlock
                [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @() }
            }
            $null = Get-DeviceFact -ComputerName 'WS01'
            $objRaw = & $script:scriptBlockSeen
            $arrEntry = @($objRaw.InstalledApplications)
            $intKeyCount = 0
            foreach ($strPath in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*') {
                $intKeyCount += @(Get-ItemProperty -Path $strPath -ErrorAction SilentlyContinue | Where-Object { $null -ne $_.PSObject.Properties['DisplayName'] -and -not [string]::IsNullOrWhiteSpace([string]$_.DisplayName) }).Count
            }
            $arrEntry.Count | Should -BeGreaterThan 0
            $arrEntry.Count | Should -Be $intKeyCount
            foreach ($objEntry in $arrEntry) {
                $objEntry.View | Should -BeIn @('64-bit', '32-bit')
                $objEntry.KeyName | Should -Not -BeNullOrEmpty
                $objEntry.SystemComponent | Should -BeIn @(0, 1)
            }
            @($arrEntry | ForEach-Object { '{0}|{1}' -f $_.View, $_.KeyName } | Sort-Object -Unique).Count | Should -Be $arrEntry.Count
        }
    }
}

Describe 'ConvertTo-DeviceInspectionReport' {
    BeforeAll {
        $script:objFull = [pscustomobject]@{
            ComputerName = 'WS01'
            InspectedAt  = '2026-11-05T10:00:00Z'
            SiteServer   = 'sms01'
            SiteCode     = 'XYZ'
            Site         = [pscustomobject]@{
                Found                 = $true
                ResourceId            = 5
                ClientInstalled       = $true
                ClientVersion         = '5.0'
                Active                = $true
                OperatingSystem       = 'Windows NT'
                LastHardwareInventory = '2026-11-02T19:50:00Z'
                InstalledApplications = @([pscustomobject]@{ Name = 'SiteApp'; Version = '1'; Publisher = 'p' })
                Collections           = @([pscustomobject]@{ CollectionId = 'SMS00001'; Name = 'All Systems' })
                Deployments           = @([pscustomobject]@{ Name = 'Example App'; Type = 'Application'; Intent = 'Required'; CollectionName = 'Pilot' })
            }
            Device       = [pscustomobject]@{
                Reachable             = $true
                OperatingSystem       = [pscustomobject]@{ Caption = 'Windows 11'; Version = '10.0.26200'; BuildNumber = '26200'; Architecture = '64-bit'; LastBootUp = '2026-11-05T02:50:41Z' }
                Client                = [pscustomobject]@{ ServiceState = 'Running'; ServiceStartMode = 'Auto'; Version = '5.0'; AssignedSiteCode = 'XYZ'; CurrentManagementPoint = 'sms01'; LastHardwareInventoryCycle = '2026-11-02T19:50:53Z'; LastDiscoveryDataCycle = '2026-11-04T23:02:36Z' }
                InstalledApplications = @([pscustomobject]@{ Name = 'DeviceApp'; Version = '2'; Publisher = 'p' })
                ClientApplications    = @([pscustomobject]@{ Name = 'PolicyApp'; InstallState = 'NotInstalled'; EvaluationState = 3; LastEvaluation = '2026-11-04T21:53:26Z' })
            }
            Problems     = @('Site: example problem')
        }
    }

    It 'prints every section' {
        $strReport = ConvertTo-DeviceInspectionReport -Inspection $script:objFull
        $strReport | Should -BeLike '*Device Inspector report: WS01*'
        $strReport | Should -BeLike '*Caption:      Windows 11*'
        $strReport | Should -BeLike '*Service CcmExec:           Running*'
        $strReport | Should -BeLike '*Resource ID:               5*'
        $strReport | Should -BeLike '*SMS00001  All Systems*'
        $strReport | Should -BeLike '*Example App | Application | Required | collection Pilot*'
        $strReport | Should -BeLike '*DeviceApp 2*'
        $strReport | Should -BeLike '*SiteApp 1*'
        $strReport | Should -BeLike '*PolicyApp | NotInstalled | evaluation state 3*'
        $strReport | Should -BeLike '*Site: example problem*'
    }

    It 'accepts pipeline input' {
        $strReport = $script:objFull | ConvertTo-DeviceInspectionReport
        $strReport | Should -BeLike '*WS01*'
    }

    It 'prints No data for skipped parts' {
        $objSkipped = [pscustomobject]@{ ComputerName = 'X'; InspectedAt = 't'; SiteServer = $null; SiteCode = $null; Site = $null; Device = $null; Problems = @() }
        $strReport = ConvertTo-DeviceInspectionReport -Inspection $objSkipped
        $strReport | Should -BeLike '*SMS Provider: not queried*'
        $strReport | Should -BeLike '*No data.*'
        $strReport | Should -BeLike '*== Problems (0) ==*'
    }

    It 'says when the site does not know the device' {
        $objMissing = [pscustomobject]@{ ComputerName = 'X'; InspectedAt = 't'; SiteServer = 's'; SiteCode = 'XYZ'; Site = [pscustomobject]@{ Found = $false }; Device = $null; Problems = @() }
        ConvertTo-DeviceInspectionReport -Inspection $objMissing | Should -BeLike '*The site does not know this device.*'
    }

    It 'limits long lists' {
        $objMany = $script:objFull.PSObject.Copy()
        $objMany.Device = [pscustomobject]@{
            Reachable             = $true
            OperatingSystem       = $null
            Client                = $null
            InstalledApplications = @(1..10 | ForEach-Object { [pscustomobject]@{ Name = ('App{0}' -f $_); Version = '1'; Publisher = '' } })
            ClientApplications    = @()
        }
        $strReport = ConvertTo-DeviceInspectionReport -Inspection $objMany -MaximumListedItems 3
        $strReport | Should -BeLike '*... 7 more*'
        $strReport | Should -Not -BeLike '*App10*'
    }
}

Describe 'Invoke-DeviceInspector.ps1' {
    It 'prints the report and writes JSON without a byte order mark' {
        $strJsonPath = Join-Path -Path $TestDrive -ChildPath 'out.json'
        $arrOutput = @(& $script:strScriptFile -ComputerName 'WS01' -SiteServer 'nonexistent.invalid' -SiteCode 'ABC' -SkipDevice -JsonPath $strJsonPath)
        $arrOutput.Count | Should -Be 1
        $arrOutput[0] | Should -BeLike '*Device Inspector report: WS01*'
        $arrByte = [System.IO.File]::ReadAllBytes($strJsonPath)
        $arrByte[0] | Should -Be 123
        $objJson = [System.IO.File]::ReadAllText($strJsonPath) | ConvertFrom-Json
        $objJson.ComputerName | Should -Be 'WS01'
        @($objJson.Problems | Where-Object { $_ -like 'Site:*' }).Count | Should -Be 1
    }

    It 'stops with one error and one message and exit code 1 for a device name that is not valid' {
        $strHost = (Get-Process -Id $PID).Path
        $strErrorFile = Join-Path -Path $TestDrive -ChildPath 'error.txt'
        $strOutFile = Join-Path -Path $TestDrive -ChildPath 'out.txt'
        $arrArgument = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script:strScriptFile), '-ComputerName', '"bad name!"')
        $objProcess = Start-Process -FilePath $strHost -ArgumentList $arrArgument -Wait -PassThru -NoNewWindow -RedirectStandardError $strErrorFile -RedirectStandardOutput $strOutFile
        $objProcess.ExitCode | Should -Be 1
        $strError = Get-Content -LiteralPath $strErrorFile -Raw
        $strError | Should -BeLike '*Enter the device name*'
        $strError | Should -Not -BeLike '*ConvertTo-DeviceInspectionReport*'
    }

    It 'parses without error' {
        $arrError = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($script:strScriptFile, [ref]$null, [ref]$arrError)
        $arrError.Count | Should -Be 0
    }

    It 'declares help for every parameter' {
        $objHelp = Get-Help -Name $script:strScriptFile -Full
        $objHelp.Synopsis | Should -Not -BeNullOrEmpty
        foreach ($objParameter in @($objHelp.parameters.parameter)) {
            $objParameter.description | Should -Not -BeNullOrEmpty -Because $objParameter.name
        }
    }
}

Describe 'Module surface' {
    It 'exports the documented public functions' {
        $arrExported = @((Get-Module -Name DeviceInspectorCommon).ExportedFunctions.Keys | Sort-Object)
        $arrExported | Should -Be @(@(
                'ConvertTo-DeviceInspectionApplicationRow', 'ConvertTo-DeviceInspectionCollectionRow', 'ConvertTo-DeviceInspectionDeploymentRow',
                'Invoke-DeviceInspectorPageCollectionBatch', 'Invoke-DeviceInspectorPageReimageMark', 'Invoke-DeviceInspectorPageScript', 'Invoke-DeviceInspectorPageCatalogAction', 'Invoke-DeviceInspectorPagePackInstall',
                'ConvertTo-DeviceInspectorHardwareRow', 'ConvertTo-DeviceInspectorAgentSettingRow', 'ConvertTo-DeviceInspectorConfigItemRow', 'ConvertTo-DeviceInspectorServiceDetailText', 'ConvertTo-DeviceInspectorProgramDetailText',
                'ConvertTo-DeviceInspectorProcessDetailText', 'ConvertTo-DeviceInspectorApplicationDetailText', 'ConvertTo-DeviceInspectorProductDetailText', 'Get-DeviceInspectorApplicationActionBlock',
                'ConvertTo-DeviceInspectionFactRow', 'ConvertTo-DeviceInspectionHtml', 'ConvertTo-DeviceInspectionJson',
                'ConvertTo-DeviceInspectionReport', 'ConvertTo-DeviceInspectionUpdateRow', 'Get-DeviceInspection',
                'Get-DeviceInspectionPatchVerdict', 'ConvertTo-DeviceInspectionVerdictLine',
                'Get-DeviceInspectorClientLogList', 'Read-DeviceInspectorClientLog', 'ConvertFrom-DeviceInspectorLogText', 'Select-DeviceInspectorLogEntry', 'Test-DeviceInspectorLogName',
                'Get-DeviceInspectorClientCache', 'Invoke-DeviceInspectorCacheDelete',
                'Test-DeviceInspectorConsole', 'Test-DeviceInspectorInput', 'Write-DeviceInspectionFile', 'Resolve-DeviceInspectorReportsPath', 'Resolve-DeviceInspectorActionLogPath', 'Write-DeviceInspectionFullLog', 'Test-DeviceInspectionInventory', 'Get-DeviceInspectorActionBlock', 'ConvertTo-DeviceInspectorRemoteRow', 'ConvertTo-DeviceInspectorResourceRow', 'ConvertTo-DeviceInspectorFieldText', 'Get-DeviceInspectorCollectionList', 'Select-DeviceInspectorAddableCollection', 'Get-DeviceInspectorDeviceList',
                'Invoke-DeviceInspectorPolicyUpdate', 'Invoke-DeviceInspectorFullInventory', 'Invoke-DeviceInspectorInventoryRepair', 'Invoke-DeviceInspectorUpdateInstall', 'Invoke-DeviceInspectorApplicationAction', 'Invoke-DeviceInspectorCollectionChange', 'ConvertTo-DeviceInspectorActionText', 'Write-DeviceInspectorActionLog', 'New-DeviceInspectorActionRecord',
                'New-DeviceInspectorActionId', 'New-DeviceInspectorActionRun', 'Get-DeviceInspectorRunningAction', 'Get-DeviceInspectorRunBlock', 'Register-DeviceInspectorActionRun', 'Unregister-DeviceInspectorActionRun', 'Add-DeviceInspectorActionId', 'Write-DeviceInspectorCloseLog', 'Get-DeviceInspectorCloseWarningText', 'Get-DeviceInspectorApplicationLabel', 'Test-DeviceInspectorProcessOwner', 'Test-DeviceInspectorExitNeeded', 'Get-DeviceInspectorDeviceKey', 'Test-DeviceInspectorRunFinished', 'Resolve-DeviceInspectorRunResult',
                'Get-DeviceInspectorService', 'Select-DeviceInspectorService', 'ConvertTo-DeviceInspectorServiceJson', 'Get-DeviceInspectorServiceWarning',
                'Invoke-DeviceInspectorServiceAction', 'Invoke-DeviceInspectorServiceStartTypeChange', 'Get-DeviceInspectorClientAction', 'Invoke-DeviceInspectorClientAction',
                'Get-DeviceInspectorClientActionHistory', 'Get-DeviceInspectorProcessList', 'Select-DeviceInspectorProcess', 'ConvertTo-DeviceInspectorProcessJson',
                'Invoke-DeviceInspectorProcessStop', 'Invoke-DeviceInspectorProcessStart', 'Get-DeviceInspectorBaselineList', 'Select-DeviceInspectorBaseline',
                'ConvertFrom-DeviceInspectorComplianceReport', 'ConvertTo-DeviceInspectorBaselineJson', 'Invoke-DeviceInspectorBaselineEvaluation', 'Get-DeviceInspectorHardwareFact',
                'Get-DeviceInspectorClientEvent', 'Get-DeviceInspectorAgentSetting', 'Set-DeviceInspectorAgentSetting', 'Get-DeviceInspectorPowerSetting',
                'Get-DeviceInspectorCollectionVariable', 'Get-DeviceInspectorDeployedApplication', 'Get-DeviceInspectorDeployedProgram', 'Get-DeviceInspectorInstalledProductDetail',
                'Select-DeviceInspectorDeployment', 'Get-DeviceInspectorDeploymentLogName', 'Invoke-DeviceInspectorDeploymentAction', 'Invoke-DeviceInspectorProgramRerun',
                'Set-DeviceInspectorDeploymentPolicyValue', 'Invoke-DeviceInspectorApplicationEvaluation',
                'ConvertTo-DeviceInspectorClientCheckRow', 'Get-DeviceInspectorClientCheck', 'ConvertTo-DeviceInspectorHealthStatus', 'ConvertFrom-DeviceInspectorCcmEvalReport',
                'ConvertTo-DeviceInspectorComponentRow', 'Get-DeviceInspectorHealth', 'ConvertTo-DeviceInspectorHealthJson',
                'Test-DeviceInspectorWinRm', 'Get-DeviceInspectorWinRmState', 'Enable-DeviceInspectorWinRm', 'Restore-DeviceInspectorWinRm',
                'Get-DeviceInspectorSignedInUser', 'Get-DeviceInspectorUserApplication', 'Get-DeviceInspectorUserApplicationCandidate', 'Invoke-DeviceInspectorUserApplicationAction', 'Invoke-DeviceInspectorUserApplicationRequest',
                'Get-DeviceInspectorRemoteViewer', 'Get-DeviceInspectorRemoteControlStatus', 'Start-DeviceInspectorRemoteControl', 'Get-DeviceInspectorRemoteControlLastLaunch',
                'Get-DeviceInspectorExecutionHistory', 'Select-DeviceInspectorExecutionHistory', 'ConvertTo-DeviceInspectorExecutionHistoryJson', 'Resolve-DeviceInspectorExecutionHistoryUser',
                'Get-DeviceInspectorExecutionHistoryBackup', 'Remove-DeviceInspectorExecutionHistory', 'Restore-DeviceInspectorExecutionHistory',
                'Get-DeviceInspectorGpResult',
                'Get-DeviceInspectorResourceRecord',
                'Get-DeviceInspectorStatusMessage', 'Get-DeviceInspectorStatusMessageDetail',
                'Get-DeviceInspectorAdhocQuery', 'Invoke-DeviceInspectorAdhocQuery', 'Get-DeviceInspectorWmiNamespace', 'Get-DeviceInspectorWmiClass',
                'Get-DeviceInspectorWmiInstance', 'Get-DeviceInspectorWmiInstanceDetail', 'Get-DeviceInspectorWmiSnippet', 'ConvertTo-DeviceInspectorWmiJson',
                'Get-DeviceInspectorSoftwareUpdate', 'Select-DeviceInspectorSoftwareUpdate', 'ConvertTo-DeviceInspectorSoftwareUpdateJson', 'Install-DeviceInspectorSoftwareUpdate',
                'Wait-DeviceInspectorSoftwareUpdate', 'Get-DeviceInspectorUpdateStatus', 'Select-DeviceInspectorUpdateStatus', 'Get-DeviceInspectorSoftwareUpdateLogName',
                'Open-DeviceInspectorRemoteConsole',
                'ConvertFrom-DeviceInspectorSchedule', 'ConvertTo-DeviceInspectorScheduleToken', 'Get-DeviceInspectorScheduleOccurrence', 'Get-DeviceInspectorServiceWindow',
                'Get-DeviceInspectorServiceWindowCalendar', 'New-DeviceInspectorServiceWindow', 'Remove-DeviceInspectorServiceWindow', 'Get-DeviceInspectorServiceWindowBackup',
                'Restore-DeviceInspectorServiceWindow',
                'Get-DeviceInspectorMaintenanceAction', 'Invoke-DeviceInspectorMaintenanceAction', 'Get-DeviceInspectorWmiRepositoryState', 'Invoke-DeviceInspectorRepair',
                'Get-DeviceInspectorDcomPermission', 'Invoke-DeviceInspectorDcomPermissionReset', 'Get-DeviceInspectorClientSetupDefault', 'Invoke-DeviceInspectorClientInstall',
                'Invoke-DeviceInspectorClientUninstall', 'Get-DeviceInspectorClientInstallScript', 'Invoke-DeviceInspectorClientInstallScript',
                'ConvertTo-DeviceInspectorHostList', 'Select-DeviceInspectorCollectionBySuffix', 'Get-DeviceInspectorCollectionCatalog', 'Get-DeviceInspectorCollectionMemberList',
                'Invoke-DeviceInspectorCollectionBatch', 'ConvertTo-DeviceInspectorSearchTerm', 'Find-DeviceInspectorDevice', 'Set-DeviceInspectorReimageMark',
                'Remove-DeviceInspectorSiteDevice',
                'Get-DeviceInspectorScriptStorePath', 'Get-DeviceInspectorScriptStoreWarning', 'Get-DeviceInspectorSavedScript', 'Save-DeviceInspectorSavedScript',
                'Set-DeviceInspectorSavedScriptRun', 'Remove-DeviceInspectorSavedScript', 'Copy-DeviceInspectorSavedScript', 'Export-DeviceInspectorSavedScript',
                'ConvertTo-DeviceInspectorSavedScriptJson', 'Get-DeviceInspectorScriptFolder', 'Get-DeviceInspectorOrgScriptWarning', 'Get-DeviceInspectorScriptLibrary',
                'New-DeviceInspectorEditorScript', 'Get-DeviceInspectorScriptPreview', 'New-DeviceInspectorScriptPolicy', 'Test-DeviceInspectorScriptRun',
                'Open-DeviceInspectorScriptFolder', 'Get-DeviceInspectorScriptConfirmText', 'Invoke-DeviceInspectorScript',
                'Get-DeviceInspectorScriptMandatoryParameter', 'Get-DeviceInspectorScriptParameter',
                'Get-DeviceInspectorActionCatalog', 'Get-DeviceInspectorPackSetting', 'Get-DeviceInspectorActionConfirmText', 'Get-DeviceInspectorActionHistory',
                'Invoke-DeviceInspectorCatalogAction', 'Test-DeviceInspectorParameterValue', 'Get-DeviceInspectorParameterForm', 'New-DeviceInspectorPackInventory',
                'Initialize-DeviceInspectorPackRoot', 'Install-DeviceInspectorPack', 'Test-DeviceInspectorPack', 'Set-DeviceInspectorPackSecret',
                'Get-DeviceInspectorPackSecretName', 'Get-DeviceInspectorPackSecret', 'Remove-DeviceInspectorPackSecret',
                'Test-DeviceInspectorToolTarget', 'Get-DeviceInspectorTool', 'Start-DeviceInspectorTool', 'Get-DeviceInspectorFolder',
                'Open-DeviceInspectorFolder', 'Get-DeviceInspectorToolLastLaunch',
                'Get-DeviceInspectorReportSection', 'Get-DeviceInspectorWorkstationReport', 'ConvertTo-DeviceInspectorWorkstationReportText', 'ConvertTo-DeviceInspectorWorkstationReportHtml',
                'Export-DeviceInspectorWorkstationReport', 'Copy-DeviceInspectorWorkstationReport',
                'Start-DeviceInspectorClientEventWatch', 'Receive-DeviceInspectorClientEvent', 'Stop-DeviceInspectorClientEventWatch', 'ConvertTo-DeviceInspectorClientEventText',
                'Get-DeviceInspectorPolicyBody',
                'Get-DeviceInspectorDefenderStatus', 'Start-DeviceInspectorDefenderScan', 'Set-DeviceInspectorDefenderRealTimeProtection', 'Get-DeviceInspectorRuckZuckCatalog',
                'Select-DeviceInspectorRuckZuckPackage', 'Get-DeviceInspectorRuckZuckCategory', 'Open-DeviceInspectorRuckZuckProductPage', 'Get-DeviceInspectorUpdateState',
                'Install-DeviceInspectorUpdate', 'Invoke-DeviceInspectorAutomaticUpdateCheck', 'Install-DeviceInspectorRuckZuckPackage', 'Get-DeviceInspectorAppV', 'Invoke-DeviceInspectorAppVAction',
                'ConvertTo-DeviceInspectorStartOption', 'Get-DeviceInspectorUsageText', 'Resolve-DeviceInspectorUserName', 'Get-DeviceInspectorConnectionWarning',
                'Get-DeviceInspectorWindowTitle', 'Test-DeviceInspectorPing', 'Get-DeviceInspectorSettingDefault', 'Set-DeviceInspectorSetting', 'Test-DeviceInspectorClientSetupText', 'Get-DeviceInspectorClientInstallCommand', 'Get-DeviceInspectorClientReinstallParameter', 'Get-DeviceInspectorNavigationGroup', 'Get-DeviceInspectorNavigationCollapsed', 'Set-DeviceInspectorNavigationCollapsed', 'Get-DeviceInspectorNavigationLayout',
                'Add-DeviceInspectorRecentDevice', 'Set-DeviceInspectorPinnedPage', 'Select-DeviceInspectorPage', 'Resolve-DeviceInspectorTheme',
                'Get-DeviceInspectorScriptTrust', 'Get-DeviceInspectorSignerCertificate', 'Resolve-DeviceInspectorSiteSetting', 'Set-DeviceInspectorSiteSetting',
                'Get-DeviceInspectorFirstRunState', 'Complete-DeviceInspectorFirstRun', 'Remove-DeviceInspectorOldLog', 'Get-DeviceInspectorSettingFileProblem',
                'Set-DeviceInspectorConnectionOption', 'Get-DeviceInspectorConnectionProbe', 'Get-DeviceInspectorDossier', 'Connect-DeviceInspectorShare',
                'Disconnect-DeviceInspectorShare', 'Open-DeviceInspectorProjectPage', 'Get-DeviceInspectorAbout', 'Get-DeviceInspectorPrerequisite',
                'Get-DeviceInspectorConsoleFolder', 'Register-DeviceInspectorConsoleExtension', 'Unregister-DeviceInspectorConsoleExtension',
                'Set-DeviceInspectorSessionCredential', 'Clear-DeviceInspectorSessionCredential', 'Get-DeviceInspectorSessionAccount'
            ) | Sort-Object)
    }

    It 'has comment-based help with an example on every public function' {
        foreach ($strName in (Get-Module -Name DeviceInspectorCommon).ExportedFunctions.Keys) {
            $objHelp = Get-Help -Name $strName -Full
            $objHelp.Synopsis | Should -Not -BeNullOrEmpty -Because $strName
            @($objHelp.examples.example).Count | Should -BeGreaterThan 0 -Because $strName
        }
    }

    It 'describes the device list read as a query, not as the cmdlets that it does not call' {
        $strDescription = (Get-Help -Name 'Get-DeviceInspectorDeviceList' -Full).description | Out-String
        $strDescription | Should -Not -Match 'Get-CMDevice|Get-CMCollectionMember'
        $strDescription | Should -Match 'query'
    }

    It 'has a valid manifest' {
        $strManifest = Join-Path -Path (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module') -ChildPath 'DeviceInspectorCommon.psd1'
        { Test-ModuleManifest -Path $strManifest } | Should -Not -Throw
    }
}

Describe 'Last hardware inventory fact' {
    BeforeAll {
        $script:fnInspection = {
            param($objSite)
            [pscustomobject]@{
                ComputerName = 'WS01'; InspectedAt = '2026-11-11T10:00:00Z'; SiteServer = 'sms01'; SiteCode = 'XYZ'
                Site = $objSite; Device = $null; Problems = @()
            }
        }
    }

    It 'shows the class time with its label in the panel rows, the report and the HTML' {
        $objSite = [pscustomobject]@{ Found = $true; ResourceId = 5; ClientInstalled = $true; ClientVersion = '5'; Active = $true; OperatingSystem = 'os'; LastLogonUserName = 'u'; LastHardwareInventory = '2026-11-05T17:41:51Z'; HardwareScanClientTime = '2026-11-10T19:22:32'; LastHardwareInventorySource = 'SMS_G_System_WORKSTATION_STATUS'; InstalledApplications = @(); Collections = @(); Deployments = @(); RequiredUpdates = @() }
        $objInspection = & $script:fnInspection $objSite
        $objRow = @(ConvertTo-DeviceInspectionFactRow -Inspection $objInspection) | Where-Object { $_.Group -eq 'Discovery Data and Hardware Inventory' -and $_.Name -eq 'Last Hardware Inventory' }
        $objRow.Value | Should -Be '2026-11-10T19:22:32 (device local time)'
        ConvertTo-DeviceInspectionReport -Inspection $objInspection | Should -BeLike '*Last hardware inventory:   2026-11-10T19:22:32 (device local time)*'
        ConvertTo-DeviceInspectionHtml -Inspection $objInspection | Should -BeLike '*2026-11-10T19:22:32 (device local time)*'
        ConvertTo-DeviceInspectionJson -Inspection $objInspection | Should -Match '"LastHardwareInventorySource":\s+"SMS_G_System_WORKSTATION_STATUS"'
    }

    It 'shows the Get-CMDevice value and says it can lag when the class has no row' {
        $objSite = [pscustomobject]@{ Found = $true; ResourceId = 5; ClientInstalled = $true; ClientVersion = '5'; Active = $true; OperatingSystem = 'os'; LastLogonUserName = 'u'; LastHardwareInventory = '2026-11-05T17:41:51Z'; HardwareScanClientTime = $null; LastHardwareInventorySource = 'Get-CMDevice'; InstalledApplications = @(); Collections = @(); Deployments = @(); RequiredUpdates = @() }
        $objInspection = & $script:fnInspection $objSite
        $objRow = @(ConvertTo-DeviceInspectionFactRow -Inspection $objInspection) | Where-Object { $_.Group -eq 'Discovery Data and Hardware Inventory' -and $_.Name -eq 'Last Hardware Inventory' }
        $objRow.Value | Should -BeLike '2026-11-05T17:41:51Z (UTC, from Get-CMDevice; can lag*'
        ConvertTo-DeviceInspectionHtml -Inspection $objInspection | Should -BeLike '*can lag a processed report*'
    }
}

Describe 'Exception text and the Problems list' {
    Context 'Get-SiteFact' {
        BeforeEach {
            InModuleScope DeviceInspectorCommon {
                Mock Get-CMDevice {
                    [pscustomobject]@{ ResourceID = 16777221; Name = 'WS01'; IsClient = $true; ClientVersion = '5.00.9146.1009'; IsActive = $true; DeviceOS = 'Microsoft Windows NT Workstation 10.0'; LastLogonUser = 'user'; LastHardwareScan = [datetime]::SpecifyKind([datetime]'2026-11-02T19:50:00', 'Utc') }
                }
            }
        }

        It 'keeps the text of a failed query out of Problems and puts it in ProblemDetail' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-SiteQuery { throw 'secret-boom-1' }
                $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
                $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
                $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem -ProblemDetail $listDetail
                $arrExpectedLabel = @(
                    'Site last hardware inventory time'
                    'Site installed applications (SMS_G_System_ADD_REMOVE_PROGRAMS)'
                    'Site installed applications (SMS_G_System_ADD_REMOVE_PROGRAMS_64)'
                    'Site collection membership'
                    'Site required updates'
                )
                $listProblem.Count | Should -Be 5
                $listDetail.Count | Should -Be 5
                for ($intIndex = 0; $intIndex -lt 5; $intIndex++) {
                    $listProblem[$intIndex] | Should -Be ('{0}: the read failed. The log file has the reason.' -f $arrExpectedLabel[$intIndex])
                    $listDetail[$intIndex] | Should -Be ('{0}: secret-boom-1' -f $arrExpectedLabel[$intIndex])
                }
                @($listProblem | Where-Object { $_ -like '*secret-boom-1*' }).Count | Should -Be 0
            }
        }

        It 'keeps the text of a failed collection name read and deployment read out of Problems' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-SiteQuery { if ($Query -like '*SMS_FullCollectionMembership*') { [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true } } }
                Mock Invoke-SiteQuery { if ($Query -like '*SMS_FullCollectionMembership*') { [pscustomobject]@{ CollectionID = 'XYZ0001F'; IsDirect = $true } }; if ($Query -like '*FROM SMS_Collection WHERE*' -or $Query -like '*FROM SMS_DeploymentSummary*') { throw 'secret-boom-1' } }
                $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
                $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
                $null = Get-SiteFact -ComputerName 'WS01' -Problems $listProblem -ProblemDetail $listDetail
                @($listProblem) | Should -Be @('Site collection names: the read failed. The log file has the reason.', 'Site deployments: the read failed. The log file has the reason.')
                @($listDetail) | Should -Be @('Site collection names: secret-boom-1', 'Site deployments: secret-boom-1')
            }
        }

        It 'works without the ProblemDetail parameter' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-SiteQuery { throw 'secret-boom-1' }
                $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
                { Get-SiteFact -ComputerName 'WS01' -Problems $listProblem } | Should -Not -Throw
                @($listProblem | Where-Object { $_ -like '*secret-boom-1*' }).Count | Should -Be 0
            }
        }
    }

    Context 'Get-DeviceFact' {
        It 'keeps the text of every failed device read out of Problems and puts it in ProblemDetail' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-Command { & $ScriptBlock }
                Mock Get-CimInstance { throw 'secret-boom-1' }
                Mock Invoke-CimMethod { throw 'secret-boom-1' }
                Mock Get-ItemProperty { }
                $objDevice = Get-DeviceFact -ComputerName 'WS01'
                $arrExpectedLabel = @('Operating system', 'Client health', 'Client application policy', 'Pending updates', 'Software update client settings', 'Last update scan', 'Maintenance windows', 'Restart state')
                @($objDevice.Problems).Count | Should -Be 8
                @($objDevice.ProblemDetail).Count | Should -Be 8
                for ($intIndex = 0; $intIndex -lt 8; $intIndex++) {
                    $objDevice.Problems[$intIndex] | Should -Be ('{0}: the read failed. The log file has the reason.' -f $arrExpectedLabel[$intIndex])
                    $objDevice.ProblemDetail[$intIndex] | Should -BeLike ('{0}: *secret-boom-1*' -f $arrExpectedLabel[$intIndex])
                }
                @($objDevice.Problems | Where-Object { $_ -like '*secret-boom-1*' }).Count | Should -Be 0
            }
        }

        It 'keeps the text of a failed client detail read out of Problems' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-Command { & $ScriptBlock }
                Mock Get-CimInstance { throw 'secret-boom-1' }
                Mock Get-CimInstance { [pscustomobject]@{ Name = 'CcmExec'; State = 'Running'; StartMode = 'Auto' } } -ParameterFilter { $ClassName -eq 'Win32_Service' }
                Mock Invoke-CimMethod { throw 'secret-boom-1' }
                Mock Get-ItemProperty { }
                $objDevice = Get-DeviceFact -ComputerName 'WS01'
                @($objDevice.Problems) | Should -Contain 'Client details: the read failed. The log file has the reason.'
                @($objDevice.ProblemDetail | Where-Object { $_ -like 'Client details: *secret-boom-1*' }).Count | Should -Be 1
                @($objDevice.Problems | Where-Object { $_ -like '*secret-boom-1*' }).Count | Should -Be 0
            }
        }

        It 'reads a root\ccm\ClientSDK date as the local clock time of the device' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-Command { & $ScriptBlock }
                Mock Invoke-CimMethod { throw 'not used' }
                Mock Get-ItemProperty { }
                # Get-CimInstance reads the +000 of the client SDK as UTC and returns the value in the local zone.
                # The text must give the clock time of the raw value as local time. This differs from the raw
                # value only on a computer that is not at UTC.
                Mock Get-CimInstance {
                    $scriptBlockCim = { param([int]$intHour) [datetime]::new(2026, 12, 19, $intHour, 0, 0, [System.DateTimeKind]::Utc).ToLocalTime() }
                    switch ($ClassName) {
                        'Win32_Service' { [pscustomobject]@{ Name = 'CcmExec'; State = 'Running'; StartMode = 'Auto' } }
                        'CCM_Application' { [pscustomobject]@{ Name = 'App'; InstallState = 'Installed'; EvaluationState = 1; LastEvalTime = (& $scriptBlockCim 9); Id = 'a'; Revision = '1'; IsMachineTarget = $true; IsPreflightOnly = $false; AllowedActions = @(); SoftwareVersion = '1'; Publisher = 'p' } }
                        'CCM_SoftwareUpdate' { [pscustomobject]@{ Name = 'Update'; ArticleID = '1'; UpdateID = 'u'; ComplianceState = 0; EvaluationState = 1; ErrorCode = 0; Deadline = (& $scriptBlockCim 17) } }
                        'CCM_ServiceWindow' { [pscustomobject]@{ Type = 4; StartTime = (& $scriptBlockCim 22); EndTime = (& $scriptBlockCim 23) } }
                    }
                }
                $scriptBlockExpected = { param([int]$intHour) [datetime]::new(2026, 12, 19, $intHour, 0, 0, [System.DateTimeKind]::Local).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture) }
                $objDevice = Get-DeviceFact -ComputerName 'WS01'
                @($objDevice.ClientApplications)[0].LastEvaluation | Should -Be (& $scriptBlockExpected 9)
                @($objDevice.PendingUpdates)[0].Deadline | Should -Be (& $scriptBlockExpected 17)
                @($objDevice.MaintenanceWindows)[0].StartTime | Should -Be (& $scriptBlockExpected 22)
                @($objDevice.MaintenanceWindows)[0].EndTime | Should -Be (& $scriptBlockExpected 23)
            }
        }

        It 'returns an empty ProblemDetail when the remote block returns none' {
            InModuleScope DeviceInspectorCommon {
                Mock Invoke-Command { [pscustomobject]@{ OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @() } }
                $objDevice = Get-DeviceFact -ComputerName 'WS01'
                @($objDevice.ProblemDetail).Count | Should -Be 0
            }
        }
    }

    Context 'Get-DeviceInspection' {
        BeforeEach {
            InModuleScope DeviceInspectorCommon {
                Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ'; SiteServer = 'sms01'; PreviousLocation = 'C:\'; CreatedDrive = $true } }
                Mock Disconnect-InspectorSite { }
                Mock Get-SiteFact { [pscustomobject]@{ Found = $true; ResourceId = 1; ClientInstalled = $true; ClientVersion = '1'; Active = $true; OperatingSystem = 'os'; LastLogonUserName = ''; LastHardwareInventory = $null; InstalledApplications = @(); Collections = @(); Deployments = @() } }
            }
        }

        It 'keeps the text of every caught exception out of Problems' {
            InModuleScope DeviceInspectorCommon {
                Mock Get-SiteFact { throw 'secret-boom-1' }
                Mock Get-DeviceFact { throw 'secret-boom-2' }
                Mock Test-DeviceInspectionInventory { throw 'secret-boom-3' }
                $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
                @($objInspection.Problems) | Should -Be @(
                    'Site: the read failed. The log file has the reason.'
                    'Device: the read failed. The log file has the reason.'
                    'Inventory check: the check failed. The log file has the reason.'
                )
                @($objInspection.ProblemDetail) | Should -Be @('Site: secret-boom-1', 'Device: secret-boom-2', 'Inventory check: secret-boom-3')
                ($objInspection.Problems -join "`n") | Should -Not -BeLike '*secret-boom*'
            }
        }

        It 'prefixes the device texts and keeps the fixed texts and the details in the same order' {
            InModuleScope DeviceInspectorCommon {
                Mock Get-DeviceFact { [pscustomobject]@{ Reachable = $true; OperatingSystem = $null; Client = $null; InstalledApplications = @(); ClientApplications = @(); Problems = @('Operating system: the read failed. The log file has the reason.', 'Pending updates: the read failed. The log file has the reason.'); ProblemDetail = @('Operating system: secret-boom-1', 'Pending updates: secret-boom-2') } }
                $objInspection = Get-DeviceInspection -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
                $objInspection.Problems.Count | Should -Be 2
                $objInspection.ProblemDetail.Count | Should -Be 2
                for ($intIndex = 0; $intIndex -lt 2; $intIndex++) {
                    ($objInspection.Problems[$intIndex] -split ': ', 3)[1] | Should -Be (($objInspection.ProblemDetail[$intIndex] -split ': ', 3)[1])
                }
            }
        }
    }

    Context 'Exports and the log file' {
        BeforeAll {
            $script:objSiteFull = [pscustomobject]@{ Found = $true; ResourceId = 5; ClientInstalled = $true; ClientVersion = '5'; Active = $true; OperatingSystem = 'os'; LastLogonUserName = 'u'; LastHardwareInventory = '2026-11-05T17:41:51Z'; HardwareScanClientTime = '2026-11-10T19:22:32'; LastHardwareInventorySource = 'SMS_G_System_WORKSTATION_STATUS'; InstalledApplications = @(); Collections = @(); Deployments = @(); RequiredUpdates = @() }
            $script:objSecret = [pscustomobject]@{
                ComputerName   = 'WS01'
                InspectedAt    = '2026-11-12T10:00:00Z'
                SiteServer     = 'sms01'
                SiteCode       = 'XYZ'
                Site           = $script:objSiteFull
                Device         = $null
                InventoryCheck = $null
                Problems       = @('Operating system: the read failed. The log file has the reason.', 'Site: the read failed. The log file has the reason.')
                ProblemDetail  = @('Operating system: secret-boom-1', 'Site: secret-boom-2')
            }
        }

        AfterEach {
            Initialize-Logging -LogPath ''
        }

        It 'carries ProblemDetail in the JSON export and keeps the raw text out of Problems' {
            $objJson = ConvertTo-DeviceInspectionJson -Inspection $script:objSecret | ConvertFrom-Json
            @($objJson.ProblemDetail) | Should -Contain 'Operating system: secret-boom-1'
            @($objJson.ProblemDetail) | Should -Contain 'Site: secret-boom-2'
            (@($objJson.Problems) -join "`n") | Should -Not -BeLike '*secret-boom*'
        }

        It 'shows the raw text in a detail section of the HTML export' {
            $strHtml = ConvertTo-DeviceInspectionHtml -Inspection $script:objSecret
            $strHtml | Should -BeLike '*Problem detail (2)*'
            $strHtml | Should -BeLike '*Operating system: secret-boom-1*'
            $strHtml | Should -BeLike '*Site: secret-boom-2*'
        }

        It 'shows the raw text in a detail section of the text report' {
            $strReport = ConvertTo-DeviceInspectionReport -Inspection $script:objSecret
            $strReport | Should -BeLike '*== Problems (2) ==*'
            $strReport | Should -BeLike '*== Problem detail (2) ==*'
            $strReport | Should -BeLike '*  Operating system: secret-boom-1*'
            $strReport | Should -BeLike '*  Site: secret-boom-2*'
        }

        It 'writes the ProblemDetail lines to the log file' {
            $strLog = Join-Path -Path $TestDrive -ChildPath 'detail.log'
            Initialize-Logging -LogPath $strLog
            Write-DeviceInspectionFullLog -Inspection $script:objSecret -LogPath $strLog | Should -BeTrue
            $strText = Get-Content -LiteralPath $strLog -Raw
            $strText | Should -Match 'Operating system: secret-boom-1'
            $strText | Should -Match 'Site: secret-boom-2'
        }

        It 'has no detail section when the inspection has no ProblemDetail property or no entry' {
            $objOld = [pscustomobject]@{ ComputerName = 'X'; InspectedAt = 't'; SiteServer = 'sms01'; SiteCode = 'XYZ'; Site = $script:objSiteFull; Device = $null; Problems = @() }
            ConvertTo-DeviceInspectionReport -Inspection $objOld | Should -Not -BeLike '*Problem detail*'
            ConvertTo-DeviceInspectionHtml -Inspection $objOld | Should -Not -BeLike '*Problem detail*'
            $objEmpty = [pscustomobject]@{ ComputerName = 'X'; InspectedAt = 't'; SiteServer = 'sms01'; SiteCode = 'XYZ'; Site = $script:objSiteFull; Device = $null; Problems = @(); ProblemDetail = @() }
            ConvertTo-DeviceInspectionReport -Inspection $objEmpty | Should -Not -BeLike '*Problem detail*'
            ConvertTo-DeviceInspectionHtml -Inspection $objEmpty | Should -Not -BeLike '*Problem detail*'
        }
    }

    Context 'Static check of the module file' {
        BeforeAll {
            $script:objModuleAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strModuleFile, [ref]$null, [ref]$null)
        }

        It 'adds no exception text to Problems inside a catch block' {
            $arrCatch = @($script:objModuleAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CatchClauseAst] }, $true))
            $arrCatch.Count | Should -BeGreaterThan 0
            $listProblemAdd = New-Object -TypeName 'System.Collections.Generic.List[object]'
            foreach ($objCatch in $arrCatch) {
                $arrFound = @($objCatch.Body.FindAll({
                            param($objNode)
                            $objNode -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                            $objNode.Member.Extent.Text -eq 'Add' -and
                            $objNode.Expression -is [System.Management.Automation.Language.VariableExpressionAst] -and
                            @('listProblem', 'Problems') -contains $objNode.Expression.VariablePath.UserPath
                        }, $true))
                foreach ($objAdd in $arrFound) {
                    $listProblemAdd.Add($objAdd)
                }
            }
            $listProblemAdd.Count | Should -BeGreaterThan 10
            foreach ($objAdd in $listProblemAdd) {
                $strArgument = (@($objAdd.Arguments) | ForEach-Object { $_.Extent.Text }) -join ' '
                $strArgument | Should -Not -Match '\$_(?![A-Za-z0-9_])' -Because ('line {0}: {1}' -f $objAdd.Extent.StartLineNumber, $objAdd.Extent.Text)
                $strArgument | Should -Not -Match 'Exception' -Because ('line {0}: {1}' -f $objAdd.Extent.StartLineNumber, $objAdd.Extent.Text)
            }
        }

        It 'throws no message that holds exception text' {
            $arrThrow = @($script:objModuleAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.ThrowStatementAst] }, $true))
            $arrThrow.Count | Should -BeGreaterThan 0
            foreach ($objThrow in $arrThrow) {
                $objThrow.Extent.Text | Should -Not -CMatch '\$_(?![A-Za-z0-9_])|Exception\.Message' -Because ('line {0}' -f $objThrow.Extent.StartLineNumber)
            }
        }
    }
}
