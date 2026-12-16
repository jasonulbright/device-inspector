#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Software updates (Module\DeviceInspector.P18.SoftwareUpdates.ps1). The file is
# dot-sourced into the module. No test reaches a device: the connection function runs the
# script block here, and the CIM reads and the install function are mocked.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P18.SoftwareUpdates.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    $objModule = Get-Module -Name DeviceInspectorCommon
    . $objModule { . $args[0] } $script:strFile

    InModuleScope DeviceInspectorCommon {
        function script:New-TestUpdate {
            param ([string]$Id = 'u1', [string]$Article = '5000001', [int]$Compliance = 0, [int]$Evaluation = 1, [object]$Deadline = $null, [long]$ErrorCode = 0, [bool]$Outside = $false)
            [pscustomobject]@{
                UpdateID = $Id; ArticleID = $Article; BulletinID = 'None'; Name = "Test update $Id"; Publisher = 'Microsoft'; Description = 'd'
                ComplianceState = $Compliance; EvaluationState = $Evaluation; PercentComplete = 0; ErrorCode = $ErrorCode; ContentSize = 10
                Deadline = $Deadline; StartTime = $null; IsUpgrade = $false; OverrideServiceWindows = $false; RebootOutsideServiceWindows = $Outside; URL = ''
            }
        }
        function script:New-TestStatus {
            param ([string]$Article, [string]$Status = 'Missing', [string]$Product = 'p', [int]$Revision = 1, [string]$UniqueId = [guid]::NewGuid().ToString())
            [pscustomobject]@{
                Article = $Article; Bulletin = ''; Language = ''; RevisionNumber = $Revision; ScanTime = [datetime]'2026-01-01 00:00'
                SourceVersion = 3; Status = $Status; Title = "Status $Article"; UniqueId = $UniqueId; ProductID = $Product
            }
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the P18 reads' {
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
        }
    }

    It 'never restarts a device' {
        $arrCommand = @([System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$null).FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        @($arrCommand | Where-Object { $_ -in 'Restart-Computer', 'Stop-Computer', 'shutdown', 'shutdown.exe' }) | Should -BeNullOrEmpty
        (Get-Content -LiteralPath $script:strFile -Raw) | Should -Not -Match 'RestartComputer'
    }
}

Describe 'Deployed updates' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @()
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Get-CimInstance { $script:arrTestUpdate }
        }
    }

    It 'lists rows with counts, marks and texts' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @(
                (New-TestUpdate -Id 'u1' -Deadline ([datetime]'2020-01-01'))
                (New-TestUpdate -Id 'u2' -Article '5000002' -Evaluation 13 -ErrorCode 2147942405)
                (New-TestUpdate -Id 'u3' -Compliance 1 -Evaluation 0)
                (New-TestUpdate -Id 'u4' -Evaluation 8)
            )
            $objResult = Get-DeviceInspectorSoftwareUpdate -ComputerName 'WS01'
            $objResult.Total | Should -Be 4
            $objResult.Required | Should -Be 3
            $objResult.Installed | Should -Be 1
            $objResult.StatusText | Should -Be 'Updates: 4. Required: 3. Installed: 1.'
            $objResult.Items[0].Overdue | Should -BeTrue
            $objResult.Items[0].IsMandatory | Should -BeTrue
            $objResult.Items[1].StateMark | Should -Be 'Failed'
            $objResult.Items[1].Outcome | Should -Be 'Failed'
            $objResult.Items[1].ErrorText | Should -Not -BeNullOrEmpty
            $objResult.Items[1].IsMandatory | Should -BeFalse
            $objResult.Items[2].Outcome | Should -Be 'Installed'
            $objResult.Items[3].StateMark | Should -Be 'Restart'
        }
    }

    It 'reads only the IDs of the follow-up' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @((New-TestUpdate -Id 'u1'), (New-TestUpdate -Id 'u2'))
            (Get-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -UpdateId 'u2').Items.UpdateId | Should -Be 'u2'
        }
    }

    It 'returns a fixed problem text when the read fails' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { throw 'WMI is broken.' }
            $objResult = Get-DeviceInspectorSoftwareUpdate -ComputerName 'WS01'
            $objResult.Total | Should -Be 0
            $objResult.StatusText | Should -BeLike '*cannot be read*'
            $objResult.ProblemDetail | Should -BeLike '*WMI is broken.*'
        }
    }

    It 'filters by article, title and Required only, with wildcards as text' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @((New-TestUpdate -Id 'u1'), (New-TestUpdate -Id 'u2' -Article '5000002' -Compliance 1))
            $arrRow = (Get-DeviceInspectorSoftwareUpdate -ComputerName 'WS01').Items
            @(Select-DeviceInspectorSoftwareUpdate -Item $arrRow -Filter 'kb5000002').UpdateId | Should -Be 'u2'
            @(Select-DeviceInspectorSoftwareUpdate -Item $arrRow -Filter '*').Count | Should -Be 0
            @(Select-DeviceInspectorSoftwareUpdate -Item $arrRow -RequiredOnly).UpdateId | Should -Be 'u1'
            (ConvertTo-DeviceInspectorSoftwareUpdateJson -Item $arrRow[0] | ConvertFrom-Json).ArticleId | Should -Be '5000001'
        }
    }
}

Describe 'Install scopes' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @(
                (New-TestUpdate -Id 'u1' -Deadline ([datetime]'2030-01-01') -Outside $true)
                (New-TestUpdate -Id 'u2')
                (New-TestUpdate -Id 'u3' -Compliance 1)
            )
            $script:arrTestCall = @()
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Get-CimInstance { $script:arrTestUpdate }
            Mock Invoke-DeviceInspectorUpdateInstall {
                $script:arrTestCall += , @($UpdateId)
                New-DeviceInspectorActionRecord -Action 'x' -ComputerName $ComputerName -DryRun ([bool]$DryRun) -Succeeded $true -Summary 'ok' -Steps @('s')
            }
        }
    }

    It 'passes the mandatory updates only, and says that it does not restart' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Mandatory -DryRun
            $objResult.Action | Should -Be 'Install all mandatory updates'
            $objResult.Mode | Should -Be 'DRY RUN'
            $script:arrTestCall[0] | Should -Be @('u1')
            $objResult.Steps[-1] | Should -BeLike 'The tool does not restart*1 of 1*'
        }
    }

    It 'passes every required update, or the selected required ones' {
        InModuleScope DeviceInspectorCommon {
            $null = Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Required -DryRun
            $null = Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Selected -UpdateId 'u2', 'u3' -DryRun
            $script:arrTestCall[0] | Should -Be @('u1', 'u2')
            $script:arrTestCall[1] | Should -Be @('u2')
        }
    }

    It 'never calls the install with an empty list' {
        InModuleScope DeviceInspectorCommon {
            (Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Selected).Succeeded | Should -BeFalse
            (Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Selected -UpdateId 'u3').Succeeded | Should -BeFalse
            $script:arrTestUpdate = @()
            (Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Required).Succeeded | Should -BeFalse
            Mock Get-CimInstance { throw 'x' }
            (Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Required).Succeeded | Should -BeFalse
            Should -Invoke Invoke-DeviceInspectorUpdateInstall -Times 0 -Exactly
        }
    }

    It 'follows until no update is busy and reports updates that are gone' {
        InModuleScope DeviceInspectorCommon {
            $script:intTestRead = 0
            Mock Get-CimInstance {
                $script:intTestRead++
                if ($script:intTestRead -lt 2) { New-TestUpdate -Id 'u1' -Evaluation 7 } else { New-TestUpdate -Id 'u1' -Evaluation 8 }
            }
            $objResult = Wait-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -UpdateId 'u1', 'u9' -IntervalSeconds 0
            $objResult.Completed | Should -BeTrue
            $script:intTestRead | Should -Be 2
            $objResult.GoneUpdateId | Should -Be @('u9')
        }
    }

    It 'gives up after the timeout while an update is busy' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestUpdate = @(New-TestUpdate -Id 'u1' -Evaluation 5)
            (Wait-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -UpdateId 'u1' -TimeoutSeconds 0).Completed | Should -BeFalse
        }
    }
}

Describe 'All detected updates' {
    BeforeAll {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Get-CimInstance {
                @(
                    (New-TestStatus -Article '1' -Revision 1)
                    (New-TestStatus -Article '1' -Revision 2)
                    (New-TestStatus -Article '1' -Product 'q' -Status 'Installed')
                    (New-TestStatus -Article '2' -Status 'Installed')
                    (New-TestStatus -Article '')
                    (New-TestStatus -Article '')
                )
            }
            $script:arrTestStatus = (Get-DeviceInspectorUpdateStatus -ComputerName 'WS01').Items
        }
    }

    It 'lists every row with a UTC scan time' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestStatus.Count | Should -Be 6
            $script:arrTestStatus[0].ScanTime | Should -Match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z'
        }
    }

    It 'hides duplicates by article, bulletin and product, and keeps the highest revision' {
        InModuleScope DeviceInspectorCommon {
            $arrRow = @(Select-DeviceInspectorUpdateStatus -Item $script:arrTestStatus -HideDuplicates)
            $arrRow.Count | Should -Be 5
            ($arrRow | Where-Object { $_.ArticleId -eq '1' -and $_.ProductId -eq 'p' }).RevisionNumber | Should -Be 2
        }
    }

    It 'filters to missing updates and by text' {
        InModuleScope DeviceInspectorCommon {
            @(Select-DeviceInspectorUpdateStatus -Item $script:arrTestStatus -MissingOnly).Count | Should -Be 4
            @(Select-DeviceInspectorUpdateStatus -Item $script:arrTestStatus -Filter 'kb2').Count | Should -Be 1
            @(Select-DeviceInspectorUpdateStatus -Item @() -MissingOnly -HideDuplicates).Count | Should -Be 0
        }
    }

    It 'lists the update logs, with WindowsUpdate.log not available' {
        InModuleScope DeviceInspectorCommon {
            $arrLog = @(Get-DeviceInspectorSoftwareUpdateLogName)
            ($arrLog | Where-Object Available).Name | Should -Be @('UpdatesDeployment.log', 'UpdatesHandler.log', 'WUAHandler.log', 'ScanAgent.log')
            foreach ($objLog in ($arrLog | Where-Object Available)) { Test-DeviceInspectorLogName -Name $objLog.Name | Should -BeTrue }
        }
    }
}

Describe 'Remote console' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon { Mock Start-RemoteConsoleProcess {} }
    }

    It 'starts nothing on a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Open-DeviceInspectorRemoteConsole -ComputerName 'WS01' -Port 5986 -UseSsl -UserName 'CONTOSO\admin' -DryRun
            $objResult.Steps[0] | Should -BeLike "*Enter-PSSession -ComputerName 'WS01' -Port 5986 -UseSSL -Credential 'CONTOSO\admin'*"
            Should -Invoke Start-RemoteConsoleProcess -Times 0 -Exactly
        }
    }

    It 'starts Windows PowerShell with no password' {
        InModuleScope DeviceInspectorCommon {
            (Open-DeviceInspectorRemoteConsole -ComputerName 'WS01').Succeeded | Should -BeTrue
            Should -Invoke Start-RemoteConsoleProcess -Times 1 -Exactly -ParameterFilter { $FilePath -like '*\powershell.exe' -and $ArgumentList -notmatch 'Password|Credential' }
        }
    }

    It 'refuses names with quotes' {
        InModuleScope DeviceInspectorCommon {
            { Open-DeviceInspectorRemoteConsole -ComputerName "a';calc" } | Should -Throw
            { Open-DeviceInspectorRemoteConsole -ComputerName 'WS01' -UserName "a';calc" } | Should -Throw
            Should -Invoke Start-RemoteConsoleProcess -Times 0 -Exactly
        }
    }
}
