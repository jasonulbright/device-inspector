#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Execution history (Module\DeviceInspector.P13.ExecutionHistory.ps1). The file is
# dot-sourced into the module. No test reaches a device: the connection function runs the
# script block here, the CIM read is mocked, and the two registry keys point to a test key
# below HKLM\SOFTWARE that the tests remove. The run needs an elevated session.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P13.ExecutionHistory.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    $script:strTestKey = 'SOFTWARE\DeviceInspectorTest-{0}' -f [guid]::NewGuid().ToString('N')
    InModuleScope DeviceInspectorCommon -Parameters @{ TestKey = $script:strTestKey } {
        $script:strExecutionHistoryKey = '{0}\History' -f $TestKey
        $script:strExecutionHistoryBackupKey = '{0}\Backup' -f $TestKey
        $script:strEntryName = 'ebd2d60f-ab77-11f1-bbdd-00155d8275fe'

        function script:New-TestEntry {
            param ([string]$Context = 'System', [string]$PackageId = 'XYZ00001', [string]$State = 'Success', [string]$Code = '0')
            $strPath = 'HKLM:\{0}\{1}\{2}\{3}' -f $script:strExecutionHistoryKey, $Context, $PackageId, $script:strEntryName
            $null = New-Item -Path $strPath -Force
            $null = New-ItemProperty -Path $strPath -Name '_ProgramID' -Value 'Install'
            $null = New-ItemProperty -Path $strPath -Name '_State' -Value $State
            $null = New-ItemProperty -Path $strPath -Name '_RunStartTime' -Value '2026/01/02 03:04:05'
            $null = New-ItemProperty -Path $strPath -Name 'SuccessOrFailureCode' -Value $Code
            $null = New-ItemProperty -Path $strPath -Name 'SuccessOrFailureReason' -Value ''
            $null = New-ItemProperty -Path $strPath -Name 'Expand' -Value '%TEMP%\a' -PropertyType ExpandString
            $null = New-ItemProperty -Path $strPath -Name 'Multi' -Value @('a', 'b') -PropertyType MultiString
            $null = New-ItemProperty -Path $strPath -Name 'Bytes' -Value ([byte[]](1, 2, 3)) -PropertyType Binary
            $null = New-ItemProperty -Path $strPath -Name 'Number' -Value 7 -PropertyType DWord
            $strPath
        }
        function script:Get-TestImage {
            param ([string]$Path)
            $objKey = Get-Item -LiteralPath $Path
            @(foreach ($strName in @($objKey.GetValueNames() | Sort-Object)) {
                    '{0}|{1}|{2}' -f $strName, $objKey.GetValueKind($strName), (@($objKey.GetValue($strName, $null, 'DoNotExpandEnvironmentNames')) -join ',')
                }) -join ';'
        }
    }
}

AfterAll {
    Remove-Item -LiteralPath ('HKLM:\{0}' -f $script:strTestKey) -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the P13 reads' {
    It 'runs no command or method that changes state in the read script blocks' {
        $arrAllowed = 'Get-CimInstance', 'ForEach-Object', 'Where-Object', 'New-Object'
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrBlock = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -like '$script:scriptBlockRead*' }, $true))
        $arrBlock.Count | Should -Be 3
        foreach ($objNode in $arrBlock) {
            $arrCommand = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrCommand | Where-Object { $arrAllowed -notcontains $_ }) | Should -BeNullOrEmpty
            $arrMember = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true) | ForEach-Object { $_.Member.Extent.Text })
            @($arrMember | Where-Object { $_ -match '^(Set|Create|Delete|Remove|Flush)' }) | Should -BeNullOrEmpty
            $objNode.Extent.Text | Should -Not -Match 'OpenSubKey\([^)]*\$true'
        }
    }

    It 'has a mandatory dry run first in every change script block' {
        InModuleScope DeviceInspectorCommon {
            foreach ($objBlock in $script:scriptBlockChangeExecutionHistoryDelete, $script:scriptBlockChangeExecutionHistoryRestore) {
                $objBlock.Ast.ParamBlock.Parameters[0].Name.VariablePath.UserPath | Should -Be 'DryRun'
            }
        }
    }
}

Describe 'Execution history on a test key' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Remove-Item -LiteralPath ('HKLM:\{0}' -f (Split-Path -Path $script:strExecutionHistoryKey -Parent)) -Recurse -Force -ErrorAction SilentlyContinue
            $script:arrTestRequest = @()
            $script:arrTestPolicy = @()
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Get-CimInstance { if ($ClassName -eq 'CCM_ExecutionRequestEx') { $script:arrTestRequest } else { $script:arrTestPolicy } }
        }
    }

    It 'lists rows with the state mark, the UTC start time and the source path' {
        InModuleScope DeviceInspectorCommon {
            $null = New-TestEntry
            $null = New-TestEntry -Context 'S-1-5-21-1-2-3-500' -PackageId 'XYZ00002' -State 'Failure' -Code '1603'
            $objResult = Get-DeviceInspectorExecutionHistory -ComputerName 'WS01'
            $objResult.Problems.Count | Should -Be 0
            $objResult.Count | Should -Be 2
            $objResult.SourcePath | Should -Be ('HKLM\{0}' -f $script:strExecutionHistoryKey)
            $objRow = $objResult.Items | Where-Object { $_.PackageId -eq 'XYZ00002' }
            $objRow.User | Should -Be 'S-1-5-21-1-2-3-500'
            $objRow.StateMark | Should -Be 'Failed'
            $objRow.ResultCode | Should -Be 1603
            $objRow.Started | Should -Be ([datetime]::new(2026, 1, 2, 3, 4, 5, [System.DateTimeKind]::Local).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'))
            $objRow.Finished | Should -Be ''
            $objRow.DeleteBlockedReason | Should -Be ''
        }
    }

    It 'gives an empty list when the key is not there' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorExecutionHistory -ComputerName 'WS01'
            $objResult.Count | Should -Be 0
            $objResult.Problems.Count | Should -Be 0
        }
    }

    It 'says why a row cannot be deleted' {
        InModuleScope DeviceInspectorCommon {
            $null = New-TestEntry -State 'Running'
            $null = New-TestEntry -PackageId 'XYZ00002'
            $script:arrTestRequest = @([pscustomobject]@{ ContentID = 'XYZ00002'; ProgramID = 'Install' })
            $arrRow = (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            ($arrRow | Where-Object PackageId -EQ 'XYZ00001').DeleteBlockedReason | Should -BeLike '*Running*'
            ($arrRow | Where-Object PackageId -EQ 'XYZ00002').DeleteBlockedReason | Should -BeLike '*run request*'
        }
    }

    It 'changes nothing on a dry run of a delete' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $script:arrTestPolicy = @([pscustomobject]@{ ADV_MandatoryAssignments = $true; PKG_PackageID = 'XYZ00001'; PRG_ProgramID = 'Install' })
            $arrRow = (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            $objResult = Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $arrRow -DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'DRY RUN'
            ($objResult.Steps -join ' ') | Should -BeLike '*required deployment*'
            Test-Path -LiteralPath $strPath | Should -BeTrue
            (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items.Count | Should -Be 0
        }
    }

    It 'saves, deletes and restores an entry with every value kind' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $strBefore = Get-TestImage -Path $strPath
            $arrRow = (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            (Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $arrRow).Succeeded | Should -BeTrue
            Test-Path -LiteralPath $strPath | Should -BeFalse
            $arrCopy = (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items
            $arrCopy.Count | Should -Be 1
            $arrCopy[0].Complete | Should -BeTrue
            (Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId $arrCopy[0].BackupId -DryRun).Succeeded | Should -BeTrue
            Test-Path -LiteralPath $strPath | Should -BeFalse
            (Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId $arrCopy[0].BackupId).Succeeded | Should -BeTrue
            Get-TestImage -Path $strPath | Should -BeExactly $strBefore
            (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items.Count | Should -Be 0
        }
    }

    It 'does not delete an entry that ran again after the list was read' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $arrRow = (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            Set-ItemProperty -LiteralPath $strPath -Name '_RunStartTime' -Value '2026/02/02 03:04:05'
            $objResult = Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $arrRow
            $objResult.Succeeded | Should -BeFalse
            Test-Path -LiteralPath $strPath | Should -BeTrue
        }
    }

    It 'does not delete when the run requests cannot be read' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $arrRow = (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            Mock Get-CimInstance { throw 'WMI is broken.' }
            (Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $arrRow).Succeeded | Should -BeFalse
            Test-Path -LiteralPath $strPath | Should -BeTrue
        }
    }

    It 'does not overwrite an entry with other data, and completes a partial one' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $strBefore = Get-TestImage -Path $strPath
            $null = Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            $strId = (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items[0].BackupId
            $null = New-Item -Path $strPath -Force
            $null = New-ItemProperty -Path $strPath -Name '_State' -Value 'Failure'
            (Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId $strId).Succeeded | Should -BeFalse
            (Get-ItemProperty -LiteralPath $strPath)._State | Should -Be 'Failure'
            Set-ItemProperty -LiteralPath $strPath -Name '_State' -Value 'Success'
            (Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId $strId).Succeeded | Should -BeTrue
            Get-TestImage -Path $strPath | Should -BeExactly $strBefore
        }
    }

    It 'does not use a copy without the complete mark' {
        InModuleScope DeviceInspectorCommon {
            $strPath = New-TestEntry
            $null = Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
            $strId = (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items[0].BackupId
            Remove-ItemProperty -LiteralPath ('HKLM:\{0}\{1}' -f $script:strExecutionHistoryBackupKey, $strId) -Name 'Complete'
            (Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId $strId).Succeeded | Should -BeFalse
            Test-Path -LiteralPath $strPath | Should -BeFalse
        }
    }

    It 'refuses a row with a name that is not expected, before it connects' {
        InModuleScope DeviceInspectorCommon {
            foreach ($hashtableBad in @{ Context = 'System\..' }, @{ PackageId = 'XYZ0000*' }, @{ EntryName = 'a|b' }, @{ StartedRaw = 'x' }) {
                $objRow = [pscustomobject]@{ Context = 'System'; PackageId = 'XYZ00001'; EntryName = $script:strEntryName; StartedRaw = '2026/01/02 03:04:05' }
                $objRow.($hashtableBad.Keys | Select-Object -First 1) = $hashtableBad.Values | Select-Object -First 1
                { Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $objRow } | Should -Throw
            }
            { Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId '..' } | Should -Throw
            Should -Invoke Invoke-ActionDeviceScript -Times 0 -Exactly
        }
    }
}

Describe 'Filter, JSON and account names' {
    It 'filters by package, program or user and takes wildcards as text' {
        InModuleScope DeviceInspectorCommon {
            $arrRow = @(
                [pscustomobject]@{ PackageId = 'XYZ00001'; ProgramId = 'Install'; User = 'System'; Context = 'System' }
                [pscustomobject]@{ PackageId = 'XYZ00002'; ProgramId = 'Run'; User = 'CONTOSO\user1'; Context = 'S-1-5-21-1' }
            )
            @(Select-DeviceInspectorExecutionHistory -Item $arrRow -Filter 'user1').Count | Should -Be 1
            # A row of the window shows the SID as a resolved user name.
            $objNamed = [pscustomobject]@{ PackageId = 'XYZ00003'; ProgramId = 'Run'; User = 'S-1-5-21-2'; UserText = 'CONTOSO\user2'; Context = 'S-1-5-21-2' }
            @(Select-DeviceInspectorExecutionHistory -Item $objNamed -Filter 'user2').Count | Should -Be 1
            @(Select-DeviceInspectorExecutionHistory -Item $arrRow -Filter 'xyz').Count | Should -Be 2
            @(Select-DeviceInspectorExecutionHistory -Item $arrRow -Filter '*').Count | Should -Be 0
            @(Select-DeviceInspectorExecutionHistory -Item $arrRow).Count | Should -Be 2
        }
    }

    It 'gives one row as a JSON object' {
        InModuleScope DeviceInspectorCommon {
            $objRow = [pscustomobject]@{ Context = 'System'; User = 'System'; PackageId = 'XYZ00001'; EntryName = 'e'; ProgramId = 'Install'; State = 'Success'; Started = ''; Finished = ''; ResultCode = 0; ResultReason = ''; DeleteBlockedReason = 'x' }
            $objJson = ConvertTo-DeviceInspectorExecutionHistoryJson -Item $objRow | ConvertFrom-Json
            $objJson.PackageId | Should -Be 'XYZ00001'
            $objJson.PSObject.Properties['DeleteBlockedReason'] | Should -BeNullOrEmpty
        }
    }

    It 'names a known SID and reports an unknown one' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            $objResult = Resolve-DeviceInspectorExecutionHistoryUser -ComputerName 'WS01' -Sid 'S-1-5-18', 'S-1-5-21-1-2-3-4444'
            ($objResult.Items | Where-Object Sid -EQ 'S-1-5-18').Name | Should -Not -BeNullOrEmpty
            ($objResult.Items | Where-Object Sid -EQ 'S-1-5-21-1-2-3-4444').Name | Should -Be ''
            $objResult.Problems.Count | Should -Be 1
        }
    }

    It 'returns a fixed problem text when the device does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
            $objResult = Get-DeviceInspectorExecutionHistory -ComputerName 'WS01'
            $objResult.Problems | Should -Be @('Cannot read WS01. The log file has the reason.')
            $objResult.ProblemDetail | Should -Be @('WinRM cannot complete the operation.')
        }
    }
}
