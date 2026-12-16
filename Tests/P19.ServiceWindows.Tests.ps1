#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Maintenance windows (Module\DeviceInspector.P19.ServiceWindows.ps1). The file is
# dot-sourced into the module. No test reaches a device: the connection function runs the
# script block here, the CIM commands are mocked, and the backup key is a test key below
# HKLM\SOFTWARE that the tests remove. The run needs an elevated session.
# The schedule strings and their values come from Convert-CMSchedule of the site.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P19.ServiceWindows.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    $script:strTestKey = 'SOFTWARE\DeviceInspectorTest-{0}' -f [guid]::NewGuid().ToString('N')
    InModuleScope DeviceInspectorCommon -Parameters @{ TestKey = $script:strTestKey } {
        $script:strServiceWindowBackupKey = '{0}\Backup' -f $TestKey

        function script:New-TestWindow {
            param ([string]$Id, [int]$Type = 5, [string]$Source = 'LOCAL', [string]$Schedules = '7ACE3E6308080000', [string]$PolicyId = '')
            if (-not $PolicyId) { $PolicyId = $Id }
            [pscustomobject]@{
                ServiceWindowID = $Id; ServiceWindowType = $Type; PolicySource = $Source; Schedules = $Schedules; PolicyID = $PolicyId
                PolicyInstanceID = $Id; PolicyRuleID = 'NONE'; PolicyVersion = '1.00'; PolicyPrecedence = $null; LastUpdateTime = [uint64]0
            }
        }
    }
}

AfterAll {
    Remove-Item -LiteralPath ('HKLM:\{0}' -f $script:strTestKey) -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Guards of the P19 script blocks' {
    It 'runs no command or method that changes state in the read script blocks' {
        $arrAllowed = 'Get-CimInstance', 'New-Object'
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrBlock = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -like '$script:scriptBlockRead*' }, $true))
        $arrBlock.Count | Should -Be 2
        foreach ($objNode in $arrBlock) {
            $arrCommand = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrCommand | Where-Object { $arrAllowed -notcontains $_ }) | Should -BeNullOrEmpty
            $arrMember = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true) | ForEach-Object { $_.Member.Extent.Text })
            @($arrMember | Where-Object { $_ -match '^(Set|Create|Delete|Remove|Flush)' }) | Should -BeNullOrEmpty
        }
    }

    It 'has a mandatory dry run first in every change script block' {
        InModuleScope DeviceInspectorCommon {
            foreach ($objBlock in $script:scriptBlockChangeServiceWindowCreate, $script:scriptBlockChangeServiceWindowDelete, $script:scriptBlockChangeServiceWindowRestore) {
                $objBlock.Ast.ParamBlock.Parameters[0].Name.VariablePath.UserPath | Should -Be 'DryRun'
            }
        }
    }
}

Describe 'Schedule tokens' {
    It 'decodes <Token> as <Expected>' -ForEach @(
        @{ Token = '7ACE3E6308080000'; Expected = 'OneTime|95|2027-03-14 22:30|0,0,0,0,0,0,0,0' }
        @{ Token = '7ACE3E4018100010'; Expected = 'Interval|180|2027-03-14 22:30|2,0,0,0,0,0,0,0' }
        @{ Token = '7ACE3E4010100600'; Expected = 'Interval|120|2027-03-14 22:30|0,6,0,0,0,0,0,0' }
        @{ Token = '7ACE3E40201F4000'; Expected = 'Weekly|240|2027-03-14 22:30|0,0,7,2,0,0,0,0' }
        @{ Token = '7ACE3E4008262000'; Expected = 'MonthlyByWeekday|60|2027-03-14 22:30|0,0,6,0,0,2,0,0' }
        @{ Token = '7ACE3E40082BCC00'; Expected = 'MonthlyByDate|60|2027-03-14 22:30|0,0,0,0,0,3,15,0' }
        @{ Token = '7ACE3E4000680400'; Expected = 'MonthlyByDate|1440|2027-03-14 22:30|0,0,0,0,0,1,0,0' }
        @{ Token = '7ACE3E4028331400'; Expected = 'MonthlyByWeekdayOffset|300|2027-03-14 22:30|0,0,3,0,2,1,0,0' }
        @{ Token = '7ACE3E4028333780'; Expected = 'MonthlyByWeekdayOffset|300|2027-03-14 22:30|0,0,3,0,3,3,0,6' }
    ) {
        $objToken = InModuleScope DeviceInspectorCommon -Parameters @{ T = $Token } { ConvertFrom-DeviceInspectorSchedule -ScheduleString $T }
        $strGot = '{0}|{1}|{2}|{3},{4},{5},{6},{7},{8},{9},{10}' -f $objToken.Kind, $objToken.DurationMinutes, $objToken.StartTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture),
        $objToken.DaySpan, $objToken.HourSpan, $objToken.DayOfWeek, $objToken.Weeks, $objToken.WeekOrder, $objToken.Months, $objToken.MonthDay, $objToken.OffsetDay
        $strGot | Should -Be $Expected
        $objToken.Text | Should -Not -BeNullOrEmpty
    }

    It 'splits a string of several tokens and ignores a bad string' {
        InModuleScope DeviceInspectorCommon {
            @(ConvertFrom-DeviceInspectorSchedule -ScheduleString '02C159C0381A200002C159C0381B2000').DayOfWeek | Should -Be @(2, 3)
            @(ConvertFrom-DeviceInspectorSchedule -ScheduleString 'xyz').Count | Should -Be 0
            @(ConvertFrom-DeviceInspectorSchedule -ScheduleString '').Count | Should -Be 0
        }
    }

    It 'encodes a one-time window as the site does' {
        InModuleScope DeviceInspectorCommon {
            ConvertTo-DeviceInspectorScheduleToken -Start ([datetime]'2027-03-14 22:30') -DurationMinutes 95 | Should -Be '7ACE3E6308080000'
            { ConvertTo-DeviceInspectorScheduleToken -Start ([datetime]'2040-01-01') -DurationMinutes 60 } | Should -Throw
        }
    }

    It 'gives the occurrences of <Token> in March to June 2027' -ForEach @(
        @{ Token = '7ACE3E6308080000'; Expected = '03-14' }
        @{ Token = '7ACE3E40201F4000'; Expected = '03-20,04-03,04-17,05-01,05-15,05-29,06-12,06-26' }
        @{ Token = '7ACE3E4008262000'; Expected = '03-26,05-28' }
        @{ Token = '7ACE3E40082BCC00'; Expected = '03-15,06-15' }
        @{ Token = '7ACE3E4000680400'; Expected = '03-31,04-30,05-31,06-30' }
        @{ Token = '7ACE3E4028333780'; Expected = '03-22,06-21' }
    ) {
        $arrGot = InModuleScope DeviceInspectorCommon -Parameters @{ T = $Token } {
            $objToken = ConvertFrom-DeviceInspectorSchedule -ScheduleString $T
            @(Get-DeviceInspectorScheduleOccurrence -Schedule $objToken -From ([datetime]'2027-03-01') -To ([datetime]'2027-07-01') | ForEach-Object { $_.Start.ToString('MM-dd', [cultureinfo]::InvariantCulture) })
        }
        ($arrGot -join ',') | Should -Be $Expected
    }

    It 'gives an interval window that started before the range' {
        InModuleScope DeviceInspectorCommon {
            $objToken = ConvertFrom-DeviceInspectorSchedule -ScheduleString '008D8E0030100008'
            $arrGot = @(Get-DeviceInspectorScheduleOccurrence -Schedule $objToken -From ([datetime]'2027-01-05 05:00') -To ([datetime]'2027-01-06 05:00'))
            $arrGot.Count | Should -Be 2
            $arrGot[0].Start | Should -Be ([datetime]'2027-01-05 04:00')
        }
    }
}

Describe 'Windows of a device' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Remove-Item -LiteralPath ('HKLM:\{0}' -f (Split-Path -Path $script:strServiceWindowBackupKey -Parent)) -Recurse -Force -ErrorAction SilentlyContinue
            $script:listTestWindow = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $script:listTestWindow.Add((New-TestWindow -Id 'local-osd'))
            $script:listTestWindow.Add((New-TestWindow -Id 'local-hours' -Type 6))
            $script:listTestWindow.Add((New-TestWindow -Id '{SITE}' -Type 4 -Source 'SMS:XYZ' -Schedules '02C7BE00181F2000'))
            $script:boolTestReboot = $false
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Start-Sleep {}
            Mock Get-CimInstance { $script:listTestWindow.ToArray() }
            $script:boolTestHardReboot = $false
            Mock Invoke-CimMethod { [pscustomobject]@{ RebootPending = $script:boolTestReboot; IsHardRebootPending = $script:boolTestHardReboot } }
            Mock New-CimInstance { $script:listTestWindow.Add([pscustomobject]$Property) }
            Mock Remove-CimInstance -RemoveParameterType 'InputObject' { $null = $script:listTestWindow.Remove($InputObject) }
        }
    }

    It 'lists local and site windows with their source and recurrence' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorServiceWindow -ComputerName 'WS01'
            $objResult.Problems.Count | Should -Be 0
            $objResult.Items.Count | Should -Be 3
            $objSite = $objResult.Items | Where-Object ServiceWindowId -EQ '{SITE}'
            $objSite.IsLocal | Should -BeFalse
            $objSite.TypeName | Should -Be 'Software updates'
            $objSite.RecurrenceText | Should -Be 'Every 1 weeks on Saturday'
            ($objResult.Items | Where-Object ServiceWindowId -EQ 'local-osd').IsLocal | Should -BeTrue
        }
    }

    It 'builds calendar entries and can hide the business hours' {
        InModuleScope DeviceInspectorCommon {
            $arrWindow = (Get-DeviceInspectorServiceWindow -ComputerName 'WS01').Items
            $arrAll = @(Get-DeviceInspectorServiceWindowCalendar -Window $arrWindow -StartDate ([datetime]'2027-03-14') -Days 7)
            $arrAll.Count | Should -Be 4
            $arrAll[0].ToolTip | Should -BeLike '*ID *'
            @(Get-DeviceInspectorServiceWindowCalendar -Window $arrWindow -StartDate ([datetime]'2027-03-14') -Days 7 -HideBusinessHours).Count | Should -Be 3
        }
    }

    It 'returns a fixed problem text when the device does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
            $objResult = Get-DeviceInspectorServiceWindow -ComputerName 'WS01'
            $objResult.Problems | Should -Be @('Cannot read WS01. The log file has the reason.')
            $objResult.Items.Count | Should -Be 0
        }
    }

    It 'changes nothing on a dry run of a create' {
        InModuleScope DeviceInspectorCommon {
            $script:boolTestReboot = $true
            $objResult = New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start (Get-Date).AddMinutes(-5) -DurationMinutes 60 -Type AllPrograms -DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'DRY RUN'
            ($objResult.Steps -join ' ') | Should -BeLike '*open now*restart is pending*'
            $script:listTestWindow.Count | Should -Be 3
        }
    }

    It 'creates a local window and gives its ID' {
        InModuleScope DeviceInspectorCommon {
            $datetimeStart = [datetime]::Today.AddDays(30).AddHours(22)
            $objResult = New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start $datetimeStart -DurationMinutes 90 -Type TaskSequence
            $objResult.Succeeded | Should -BeTrue
            $objNew = $script:listTestWindow[3]
            $objNew.ServiceWindowID | Should -Be $objResult.ServiceWindowId
            $objNew.PolicySource | Should -Be 'LOCAL'
            $objNew.ServiceWindowType | Should -Be 5
            $objNew.Schedules | Should -Be (ConvertTo-DeviceInspectorScheduleToken -Start $datetimeStart -DurationMinutes 90)
        }
    }

    It 'refuses a window in the past and keeps the ID in the failure text' {
        InModuleScope DeviceInspectorCommon {
            $objResult = New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start ([datetime]'2020-01-01') -DurationMinutes 60 -Type Program
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike ('*{0}*' -f $objResult.ServiceWindowId)
            $script:listTestWindow.Count | Should -Be 3
        }
    }

    It 'warns when the device has no other window' {
        InModuleScope DeviceInspectorCommon {
            $script:listTestWindow.Clear()
            $objResult = New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start (Get-Date).AddDays(1) -DurationMinutes 60 -Type Program -DryRun
            ($objResult.Steps -join ' ') | Should -BeLike '*no other maintenance window*'
        }
    }

    It 'warns about a pending hard restart alone' {
        InModuleScope DeviceInspectorCommon {
            $script:boolTestHardReboot = $true
            $objResult = New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start (Get-Date).AddDays(1) -DurationMinutes 60 -Type Program -DryRun
            ($objResult.Steps -join ' ') | Should -BeLike '*restart is pending*'
        }
    }

    It 'warns when a delete leaves no window, in a dry run and in a run' {
        InModuleScope DeviceInspectorCommon {
            $script:listTestWindow.RemoveAt(2)
            foreach ($boolDry in $true, $false) {
                $objResult = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -AllLocal -DryRun:$boolDry
                ($objResult.Steps -join ' ') | Should -BeLike '*No maintenance window remains*'
            }
        }
    }

    It 'does not warn about a delete when a window remains or only business hours go' {
        InModuleScope DeviceInspectorCommon {
            foreach ($strId in 'local-osd', 'local-hours') {
                $objResult = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId $strId -DryRun
                ($objResult.Steps -join ' ') | Should -Not -BeLike '*No maintenance window remains*'
            }
            $script:listTestWindow.RemoveAt(2)
            $objResult = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId 'local-hours' -DryRun
            ($objResult.Steps -join ' ') | Should -Not -BeLike '*No maintenance window remains*'
        }
    }

    It 'warns when a restored window is open now (UTC: <Utc>, hours from now: <Hours>)' -ForEach @(
        @{ Utc = $false; Hours = -1 }, @{ Utc = $true; Hours = -1 }, @{ Utc = $false; Hours = 48 }, @{ Utc = $true; Hours = 48 }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Utc = $Utc; Hours = $Hours } {
            $datetimeNow = Get-Date
            if ($Utc) { $datetimeNow = [datetime]::UtcNow }
            $strToken = ConvertTo-DeviceInspectorScheduleToken -Start $datetimeNow.AddHours($Hours) -DurationMinutes 180
            if ($Utc) { $strToken = '{0:X16}' -f ([System.Convert]::ToUInt64($strToken, 16) -bor [uint64]1) }
            $script:listTestWindow[0].Schedules = $strToken
            $null = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId 'local-osd'
            $strId = (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items[0].BackupId
            foreach ($boolDry in $true, $false) {
                $strStep = (Restore-DeviceInspectorServiceWindow -ComputerName 'WS01' -BackupId $strId -DryRun:$boolDry).Steps -join ' '
                if ($Hours -lt 0) { $strStep | Should -BeLike '*open now*' } else { $strStep | Should -Not -BeLike '*open now*' }
            }
        }
    }

    It 'keeps a UTC window at the edge of the range (local start hour <Hour>)' -ForEach @(@{ Hour = 23 }, @{ Hour = 0 }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Hour = $Hour } {
            # The test needs a computer whose clock differs from UTC; the lab does.
            $datetimeLocal = New-Object -TypeName System.DateTime -ArgumentList 2027, 6, 10, $Hour, 30, 0, ([System.DateTimeKind]::Local)
            $strToken = ConvertTo-DeviceInspectorScheduleToken -Start $datetimeLocal.ToUniversalTime() -DurationMinutes 20
            $strToken = '{0:X16}' -f ([System.Convert]::ToUInt64($strToken, 16) -bor [uint64]1)
            $objWindow = [pscustomobject]@{ ServiceWindowId = 'u'; Type = 1; TypeName = 'All deployments'; IsLocal = $true; Schedules = @(ConvertFrom-DeviceInspectorSchedule -ScheduleString $strToken) }
            $arrEntry = @(Get-DeviceInspectorServiceWindowCalendar -Window $objWindow -StartDate $datetimeLocal.Date -Days 1)
            $arrEntry.Count | Should -Be 1
            $arrEntry[0].Start | Should -Be $datetimeLocal
            @(Get-DeviceInspectorServiceWindowCalendar -Window $objWindow -StartDate $datetimeLocal.Date.AddDays(1) -Days 1).Count | Should -Be 0
            @(Get-DeviceInspectorServiceWindowCalendar -Window $objWindow -StartDate $datetimeLocal.Date.AddDays(-1) -Days 1).Count | Should -Be 0
        }
    }

    It 'refuses a window of the site and an unknown ID' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId '{SITE}', 'nothing'
            $objResult.Succeeded | Should -BeFalse
            $script:listTestWindow.Count | Should -Be 3
        }
    }

    It 'takes every local window but the business hours, and nothing on a dry run' {
        InModuleScope DeviceInspectorCommon {
            (Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -AllLocal -DryRun).Succeeded | Should -BeTrue
            $script:listTestWindow.Count | Should -Be 3
            (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items.Count | Should -Be 0
            (Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -AllLocal).Succeeded | Should -BeTrue
            @($script:listTestWindow | ForEach-Object { $_.ServiceWindowID }) | Should -Be @('local-hours', '{SITE}')
        }
    }

    It 'saves, deletes and restores a window with the same values' {
        InModuleScope DeviceInspectorCommon {
            $script:listTestWindow[1].PolicyID = 'other-id'
            (Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId 'local-hours').Succeeded | Should -BeTrue
            $arrCopy = (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items
            $arrCopy.Count | Should -Be 1
            $arrCopy[0].Complete | Should -BeTrue
            (Restore-DeviceInspectorServiceWindow -ComputerName 'WS01' -BackupId $arrCopy[0].BackupId -DryRun).Succeeded | Should -BeTrue
            $script:listTestWindow.Count | Should -Be 2
            (Restore-DeviceInspectorServiceWindow -ComputerName 'WS01' -BackupId $arrCopy[0].BackupId).Succeeded | Should -BeTrue
            $objBack = $script:listTestWindow[2]
            $objBack.PolicyID | Should -Be 'other-id'
            $objBack.ServiceWindowType | Should -Be 6
            $objBack.Schedules | Should -Be '7ACE3E6308080000'
            (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items.Count | Should -Be 0
        }
    }

    It 'does not restore over a window with other data' {
        InModuleScope DeviceInspectorCommon {
            $null = Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId 'local-osd'
            $strId = (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items[0].BackupId
            $script:listTestWindow.Add((New-TestWindow -Id 'local-osd' -Schedules '02C7BE00181F2000'))
            (Restore-DeviceInspectorServiceWindow -ComputerName 'WS01' -BackupId $strId).Succeeded | Should -BeFalse
            (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items.Count | Should -Be 1
        }
    }

    It 'does not delete when the copy cannot be saved' {
        InModuleScope DeviceInspectorCommon {
            $strKeep = $script:strServiceWindowBackupKey
            $script:strServiceWindowBackupKey = 'SOFTWARE\' + ('x' * 300)
            try {
                (Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -ServiceWindowId 'local-osd').Succeeded | Should -BeFalse
            } finally {
                $script:strServiceWindowBackupKey = $strKeep
            }
            $script:listTestWindow.Count | Should -Be 3
        }
    }
}
