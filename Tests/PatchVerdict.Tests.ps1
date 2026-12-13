#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Unit tests of the update verdict. Get-DeviceInspectionPatchVerdict reads only the inspection object, so
# the tests need no site and no device.
param ()

BeforeAll {
    Import-Module -Name (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    # A healthy device: the client runs, updates are on, the scan is recent, nothing is missing.
    function New-TestInspection {
        [pscustomobject]@{
            ComputerName = 'WS01'
            InspectedAt  = '2026-12-12T12:00:00Z'
            SiteServer   = 'sms01'
            SiteCode     = 'XYZ'
            Site         = [pscustomobject]@{
                Found               = $true
                ClientInstalled     = $true
                RequiredUpdates     = @()
                RequiredUpdatesRead = $true
                Deployments         = @([pscustomobject]@{ Name = 'Updates'; Type = 'Software update' })
                DeploymentsRead     = $true
                ResourceCount       = 1
                HasUpdateState      = $true
            }
            Device       = [pscustomobject]@{
                Client             = [pscustomobject]@{ ServiceState = 'Running' }
                UpdateStatus       = [pscustomobject]@{
                    ClientPresent          = $true
                    SoftwareUpdatesEnabled = $true
                    ScanRead               = $true
                    LastScan               = '2026-12-11T12:00:00Z'
                    PendingRead            = $true
                    RebootPending          = $false
                    HardRebootPending      = $false
                    WindowRead             = $true
                }
                MaintenanceWindows = @()
                PendingUpdates     = @()
            }
            Problems     = @()
        }
    }

    function New-TestRequired {
        param([string]$Article = '5001', [string]$Guid = '11111111-1111-1111-1111-111111111111', [bool]$Superseded = $false)
        [pscustomobject]@{ ArticleId = $Article; UniqueId = $Guid; ModelName = ('Site_A/SUM_{0}' -f $Guid); IsSuperseded = $Superseded }
    }

    function New-TestPending {
        param([int]$State, [string]$Article = '5001', [string]$Guid = '11111111-1111-1111-1111-111111111111', [object]$Deadline = '2026-12-01T00:00:00Z', [long]$ErrorCode = 0)
        [pscustomobject]@{ ArticleId = $Article; UpdateId = ('Site_A/SUM_{0}' -f $Guid); EvaluationState = $State; Deadline = $Deadline; ErrorCode = $ErrorCode }
    }

    function Add-TestPendingUpdate {
        param($Inspection, [object[]]$Pending)
        $Inspection.Device.PendingUpdates = @($Pending)
        $Inspection.Site.RequiredUpdates = @(New-TestRequired)
    }

    function Get-TestRule {
        param($Inspection)
        @((Get-DeviceInspectionPatchVerdict -Inspection $Inspection).Findings | ForEach-Object { $_.Rule })
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Update verdict rules' {
    It 'rule 1: the site has no record of the device' {
        $objInspection = New-TestInspection
        $objInspection.Site = [pscustomobject]@{ Found = $false }
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be 'The site has no record of this device.'
        $objVerdict.Findings[0].Rule | Should -Be 1
    }

    It 'rule 1: the client is not installed' {
        $objInspection = New-TestInspection
        $objInspection.Device.Client = $null
        $objInspection.Device.UpdateStatus.ClientPresent = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'The ConfigMgr client is not installed on this device.'
    }

    It 'rule 2: the device could not be read, and only the site data is given' {
        $objInspection = New-TestInspection
        $objInspection.Device = $null
        $objInspection.Problems = @('Device: the read failed. The log file has the reason.')
        $objInspection.Site.RequiredUpdates = @(New-TestRequired)
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be 'The device could not be read.'
        @($objVerdict.Findings).Count | Should -Be 1
        $objVerdict.Findings[0].Detail | Should -Be 'The site lists 1 required update. 1 software update deployment targets its collections.'
        $objVerdict.Findings[0].Articles | Should -Be 'KB5001'
    }

    It 'rule 2: says that the device was not read when the read was skipped' {
        $objInspection = New-TestInspection
        $objInspection.Device = $null
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'The device was not read.'
    }

    It 'rule 2: does not give a count of 0 when the site has no software update state' {
        $objInspection = New-TestInspection
        $objInspection.Device = $null
        $objInspection.Site.HasUpdateState = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Findings[0].Detail | Should -BeLike 'The site has no software update state for this device.*'
    }

    It 'rule 3: the CcmExec service is not running' {
        $objInspection = New-TestInspection
        $objInspection.Device.Client.ServiceState = 'Stopped'
        $objInspection.Device.UpdateStatus.PendingRead = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'The SMS Agent Host (CcmExec) service is not running.'
        Get-TestRule $objInspection | Should -Be @(3)
    }

    It 'rule 4: software updates are off' {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.SoftwareUpdatesEnabled = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -BeLike 'Software updates are turned off*'
    }

    It 'rule 5: <Name>' -ForEach @(
        @{ Name = 'no scan is recorded'; Scan = $null; Expected = 'The client recorded no software update scan time.' }
        @{ Name = 'the scan is older than 7 days'; Scan = '2026-12-05T11:00:00Z'; Expected = 'The last software update scan time that the client recorded is more than 7 days old.' }
    ) {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.LastScan = $Scan
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be $Expected
    }

    It 'rule 5: a scan of exactly 7 days, or a scan that was not read, is no cause' {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.LastScan = '2026-12-05T12:00:00Z'
        Get-TestRule $objInspection | Should -Be @(6)
        $objInspection.Device.UpdateStatus.LastScan = $null
        $objInspection.Device.UpdateStatus.ScanRead = $false
        Get-TestRule $objInspection | Should -Be @(6)
    }

    It 'rule 6: no required update is missing, as of the scan date' {
        (Get-DeviceInspectionPatchVerdict -Inspection (New-TestInspection)).Verdict | Should -Be 'The site and the Configuration Manager client list no missing required update. The client recorded its last scan time on 2026-12-11 (UTC).'
    }

    It 'rule 6: does not apply when a list was not read' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdatesRead = $false
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        @($objVerdict.Findings).Count | Should -Be 0
        $objVerdict.Verdict | Should -Be 'No cause is known, because the required updates were not read from the site.'
        $objInspection.Site.RequiredUpdatesRead = $true
        $objInspection.Device.UpdateStatus.PendingRead = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'No cause is known, because the pending updates of the client were not read.'
    }

    It 'rule 6: says that the site has no software update state' {
        $objInspection = New-TestInspection
        $objInspection.Site.HasUpdateState = $false
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'The site has no software update state for this device.'
    }

    It 'rule 6: says that only superseded updates are listed as required' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdates = @(New-TestRequired -Superseded $true)
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be 'The site lists only superseded updates as required, and the client lists no pending update.'
        Get-TestRule $objInspection | Should -Be @(6)
    }

    It 'rule 6: is not given when more than one device record has the name' {
        $objInspection = New-TestInspection
        $objInspection.Site.ResourceCount = 2
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        @($objVerdict.Findings).Count | Should -Be 0
        $objVerdict.Verdict | Should -Be 'No cause is known, and more than one device record has this name.'
    }

    It 'rule 6: is not given when software updates are off' {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.SoftwareUpdatesEnabled = $false
        Get-TestRule $objInspection | Should -Be @(4)
    }

    It 'rule 6: is not given when the client settings were not read' {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.SoftwareUpdatesEnabled = $null
        Get-TestRule $objInspection | Should -Not -Contain 6
    }

    It 'rule 7: a restart is pending (<Name>)' -ForEach @(
        @{ Name = 'restart state'; State = -1 }
        @{ Name = 'state 8'; State = 8 }
        @{ Name = 'state 9'; State = 9 }
        @{ Name = 'state 10'; State = 10 }
    ) {
        $objInspection = New-TestInspection
        if ($State -lt 0) {
            $objInspection.Device.UpdateStatus.RebootPending = $true
        } else {
            Add-TestPendingUpdate $objInspection @(New-TestPending -State $State)
        }
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        @($objVerdict.Findings | Where-Object { $_.Rule -eq 7 }).Count | Should -Be 1
        @($objVerdict.Findings | Where-Object { $_.Rule -eq 7 })[0].Text | Should -Be 'A restart is pending on this device.'
    }

    It 'rule 8: an update failed, with the error code in hexadecimal' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 13 -ErrorCode 2147944003)
        Mock -ModuleName DeviceInspectorCommon Get-SuiteErrorText { '' }
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be '1 update failed to install.'
        $objVerdict.Findings[0].Detail | Should -Be 'Error code: 0x80070643.'
        $objVerdict.Findings[0].Count | Should -Be 1
        $objVerdict.Findings[0].Articles | Should -Be 'KB5001'
    }

    It 'rule 8: shows the text after each error code that has one' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(
            New-TestPending -State 13 -ErrorCode 5
            New-TestPending -State 13 -ErrorCode 2147944003 -Article '5002' -Guid '22222222-2222-2222-2222-222222222222'
        )
        Mock -ModuleName DeviceInspectorCommon Get-SuiteErrorText { if ($Code -eq 2147944003) { "Fatal error`r`nduring installation." } else { '' } }
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        @($objVerdict.Findings | Where-Object { $_.Rule -eq 8 })[0].Detail | Should -Be 'Error code: 0x00000005, 0x80070643 (Fatal error during installation).'
    }

    It 'rule 9: names the next window of type 1 or 4 and ignores business hours' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 14)
        $objInspection.Device.MaintenanceWindows = @(
            [pscustomobject]@{ Type = 6; StartTime = '2026-12-12T17:00:00Z'; EndTime = '2026-12-13T00:00:00Z' }
            [pscustomobject]@{ Type = 1; StartTime = '2026-12-20T01:00:00Z'; EndTime = '2026-12-20T03:00:00Z' }
            [pscustomobject]@{ Type = 4; StartTime = '2026-12-13T01:00:00Z'; EndTime = '2026-12-13T03:00:00Z' }
        )
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be '1 update waits for a maintenance window.'
        $objVerdict.Findings[0].Detail | Should -Be 'The next software update maintenance window starts on 2026-12-13 01:00 (UTC).'
    }

    It 'rule 9: says when no next window is known' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 14)
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Findings[0].Detail | Should -Be 'The client reports no next maintenance window for software updates.'
    }

    It 'rule 9: uses only the software update windows when one exists' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 14)
        $objInspection.Device.MaintenanceWindows = @(
            [pscustomobject]@{ Type = 1; StartTime = '2026-12-13T01:00:00Z'; EndTime = '2026-12-13T03:00:00Z' }
            [pscustomobject]@{ Type = 4; StartTime = '2026-12-20T01:00:00Z'; EndTime = '2026-12-20T03:00:00Z' }
        )
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Findings[0].Detail | Should -Be 'The next software update maintenance window starts on 2026-12-20 01:00 (UTC).'
        $objInspection.Device.MaintenanceWindows = @($objInspection.Device.MaintenanceWindows[0])
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Findings[0].Detail | Should -Be 'The next maintenance window starts on 2026-12-13 01:00 (UTC).'
    }

    It 'rule 10: state <State> gives "<Expected>"' -ForEach @(
        @{ State = 2; Expected = '1 update is in progress.' }
        @{ State = 7; Expected = '1 update is in progress.' }
        @{ State = 11; Expected = '1 update is in progress.' }
        @{ State = 15; Expected = '1 update waits for a user.' }
        @{ State = 19; Expected = '1 update waits for a user.' }
        @{ State = 21; Expected = '1 update waits to retry the installation.' }
        @{ State = 22; Expected = '1 update waits for presentation mode to end.' }
        @{ State = 23; Expected = '1 update waits for orchestration.' }
    ) {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State $State)
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be $Expected
        Get-TestRule $objInspection | Should -Be @(10)
    }

    It 'rule 11: states what the lists show when no software update deployment targets the device' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdates = @(New-TestRequired)
        $objInspection.Site.Deployments = @([pscustomobject]@{ Name = 'App'; Type = 'Application' })
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be 'The site lists 1 required update that the client does not list.'
        $objVerdict.Findings[0].Detail | Should -BeLike 'No software update deployment targets the collections of this device.*already installed and the site status is old.'
        $objVerdict.Findings[0].Count | Should -Be 1
        $objVerdict.Findings[0].Articles | Should -Be 'KB5001'
    }

    It 'rule 11: gives the possible causes and does not count superseded updates' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdates = @(
            New-TestRequired
            New-TestRequired -Article '4001' -Guid '33333333-3333-3333-3333-333333333333' -Superseded $true
        )
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be 'The site lists 1 required update that the client does not list.'
        $objVerdict.Findings[0].Detail | Should -BeLike 'Possible causes: *already installed and the site status is old*1 more is superseded.'
        $objVerdict.Findings[0].Articles | Should -Be 'KB5001'
    }

    It 'rule 11: compares the update GUID before the article ID' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdates = @(
            New-TestRequired
            New-TestRequired -Guid '22222222-2222-2222-2222-222222222222'
        )
        $objInspection.Device.PendingUpdates = @(New-TestPending -State 0 -Deadline $null)
        $objFinding = @((Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Findings | Where-Object { $_.Rule -eq 11 })
        $objFinding.Count | Should -Be 1
        $objFinding[0].Count | Should -Be 1
    }

    It 'rule 11: compares the article ID when one side has no GUID' {
        $objInspection = New-TestInspection
        $objInspection.Site.RequiredUpdates = @([pscustomobject]@{ ArticleId = '5001'; IsSuperseded = $false })
        $objInspection.Device.PendingUpdates = @(New-TestPending -State 0 -Deadline $null)
        Get-TestRule $objInspection | Should -Be @(13)
    }

    It 'rule 12: the deadline passed and no installation is in progress' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 1)
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be '1 update is past the deadline with no installation in progress.'
        Get-TestRule $objInspection | Should -Be @(12)
    }

    It 'rule 13: a deadline in the future, and no deadline' {
        $objInspection = New-TestInspection
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 0 -Deadline '2026-12-20T00:00:00Z')
        $objVerdict = Get-DeviceInspectionPatchVerdict -Inspection $objInspection
        $objVerdict.Verdict | Should -Be '1 deployed update has a deadline in the future.'
        $objVerdict.Findings[0].Detail | Should -Be 'The first deadline is 2026-12-20 00:00 (UTC).'
        Add-TestPendingUpdate $objInspection @(New-TestPending -State 1 -Deadline $null)
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be '1 deployed update has no deadline.'
    }

    It 'does not count an installed update (state 12) as pending' {
        $objInspection = New-TestInspection
        $objInspection.Device.PendingUpdates = @(New-TestPending -State 12)
        Get-TestRule $objInspection | Should -Be @(6)
    }
}

Describe 'Update verdict order' {
    It 'returns every cause in rule order, and the first one is the verdict' {
        $objInspection = New-TestInspection
        $objInspection.Device.Client.ServiceState = 'Stopped'
        $objInspection.Device.UpdateStatus.SoftwareUpdatesEnabled = $false
        $objInspection.Device.UpdateStatus.LastScan = '2026-11-01T00:00:00Z'
        $objInspection.Device.UpdateStatus.RebootPending = $true
        $objInspection.Device.PendingUpdates = @(
            New-TestPending -State 1 -Guid '00000000-0000-0000-0000-000000000001'
            New-TestPending -State 0 -Guid '00000000-0000-0000-0000-000000000002' -Deadline $null
            New-TestPending -State 7 -Guid '00000000-0000-0000-0000-000000000003'
            New-TestPending -State 14 -Guid '00000000-0000-0000-0000-000000000004'
            New-TestPending -State 13 -Guid '00000000-0000-0000-0000-000000000005'
        )
        $objInspection.Site.RequiredUpdates = @(New-TestRequired -Guid '99999999-9999-9999-9999-999999999999')
        Get-TestRule $objInspection | Should -Be @(3, 4, 5, 7, 8, 9, 10, 11, 12, 13)
        (Get-DeviceInspectionPatchVerdict -Inspection $objInspection).Verdict | Should -Be 'The SMS Agent Host (CcmExec) service is not running.'
    }

    It 'keeps rule 5 ahead of rule 6' {
        $objInspection = New-TestInspection
        $objInspection.Device.UpdateStatus.LastScan = '2026-11-01T00:00:00Z'
        Get-TestRule $objInspection | Should -Be @(5, 6)
    }
}

Describe 'Update verdict lines and exports' {
    BeforeAll {
        $script:objInspection = New-TestInspection
        $script:objInspection.Device.UpdateStatus.RebootPending = $true
        Add-TestPendingUpdate $script:objInspection @(New-TestPending -State 13 -ErrorCode 5)
        Mock -ModuleName DeviceInspectorCommon Get-SuiteErrorText { '' }
    }

    It 'gives the detail of the first finding, then one line for each other finding' {
        $arrLine = @(ConvertTo-DeviceInspectionVerdictLine -Verdict (Get-DeviceInspectionPatchVerdict -Inspection $script:objInspection))
        $arrLine[0] | Should -Be 'Restart the device.'
        $arrLine[1] | Should -Be '- 1 update failed to install. Error code: 0x00000005. Affected: KB5001.'
    }

    It 'puts the verdict in the HTML export' {
        $objExport = New-TestInspection
        $objExport.Site = $null
        $objExport.Device = $null
        ConvertTo-DeviceInspectionHtml -Inspection $objExport | Should -BeLike '*<h2>Update verdict</h2>*The device was not read.*'
    }

    It 'puts the verdict in the text report' {
        $objExport = New-TestInspection
        $objExport.Site = $null
        $objExport.Device = $null
        ConvertTo-DeviceInspectionReport -Inspection $objExport | Should -BeLike '*== Update verdict ==*The device was not read.*'
    }
}
