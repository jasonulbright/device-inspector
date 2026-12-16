#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P6.Processes.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    $script:objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$null)
    # Processes that this test file starts. Only these are ever stopped.
    $script:listOwn = New-Object -TypeName 'System.Collections.Generic.List[object]'

    function Start-TestProcess {
        $objProcess = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\PING.EXE') -ArgumentList '-n 120 127.0.0.1' -WindowStyle Hidden -PassThru
        $script:listOwn.Add($objProcess)
        $objRead = Get-CimInstance -ClassName 'Win32_Process' -Filter ('ProcessId = {0}' -f $objProcess.Id)
        [pscustomobject]@{
            Process   = $objProcess
            ProcessId = [int64]$objProcess.Id
            Name      = [string]$objRead.Name
            StartedAt = $objRead.CreationDate.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.ffffffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        }
    }

    function Invoke-StopBlock {
        param ([bool]$DryRun, [int64]$ProcessId, [string]$Name, [string]$StartedAt, [string[]]$CriticalImage)
        & (Get-Module DeviceInspectorCommon) {
            param($d, $c, $i, $n, $s)
            if (-not $c) { $c = $script:arrDeviceInspectorCriticalImage }
            # The block is defined in the module scope, where the file was loaded.
            & $script:scriptBlockProcessStop $d $c $i $n $s
        } $DryRun $CriticalImage $ProcessId $Name $StartedAt
    }
}

AfterAll {
    foreach ($objProcess in $script:listOwn) {
        if (-not $objProcess.HasExited) { $objProcess.Kill() }
    }
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the process list' {
    It 'calls no command that changes state in the list block and the read functions' {
        $arrForbidden = @(
            'Set-CimInstance', 'New-CimInstance', 'Remove-CimInstance', 'Invoke-WmiMethod', 'Set-WmiInstance', 'Remove-WmiObject',
            'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'Remove-Item', 'Set-Content', 'Add-Content', 'Out-File',
            'New-Item', 'Copy-Item', 'Move-Item', 'Set-Service', 'Start-Service', 'Stop-Service', 'Restart-Service', 'Start-Process',
            'Stop-Process', 'Restart-Computer', 'Stop-Computer', 'Add-Type', 'Invoke-Expression', 'Set-Item', 'Clear-Content'
        )
        $arrNode = @($script:objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:scriptBlockProcessList' }, $true))
        $arrNode += @($script:objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Get-DeviceInspectorProcessList', 'Select-DeviceInspectorProcess', 'ConvertTo-DeviceInspectorProcessJson' }, $true))
        $arrNode.Count | Should -Be 4
        foreach ($objNode in $arrNode) {
            $arrCommand = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ })
            @($arrCommand | Where-Object { $arrForbidden -contains $_ }) | Should -BeNullOrEmpty
        }
    }

    It 'calls only GetOwner as a CIM method in the list block' {
        $objNode = $script:objAst.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:scriptBlockProcessList' }, $true)
        $arrCall = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-CimMethod' }, $true))
        $arrCall.Count | Should -Be 1
        $arrCall[0].Extent.Text | Should -BeExactly "Invoke-CimMethod -InputObject `$objInstance -MethodName 'GetOwner'"
    }

    It 'keeps every CIM method call out of the functions' {
        foreach ($objFunction in @($script:objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))) {
            $arrCommand = @($objFunction.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
            $arrCommand | Should -Not -Contain 'Invoke-CimMethod' -Because $objFunction.Name
        }
    }

    It 'is plain ASCII' {
        foreach ($strPath in $script:strFile, $PSCommandPath) {
            if (-not $strPath) { continue }
            @([System.IO.File]::ReadAllBytes($strPath) | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        }
    }
}

Describe 'Process list on a device' {
    It 'returns this computer processes with owner, start time and protection' {
        $objStarted = Start-TestProcess
        $objRaw = & (Get-Module DeviceInspectorCommon) { & $script:scriptBlockProcessList $script:arrDeviceInspectorCriticalImage 60 }
        $objRow = @($objRaw.Processes | Where-Object { $_.ProcessId -eq $objStarted.ProcessId })
        $objRow.Count | Should -Be 1
        $objRow[0].Name | Should -Be 'PING.EXE'
        $objRow[0].Owner | Should -Match '\\'
        $objRow[0].StartedAt | Should -Be $objStarted.StartedAt
        $objRow[0].IsRecent | Should -BeTrue
        $objRow[0].CommandLine | Should -Match '127\.0\.0\.1'
        $objRow[0].ParentProcessId | Should -Be $PID
        $objRow[0].ThreadCount | Should -BeGreaterThan 0
        $objRow[0].WorkingSetBytes | Should -BeGreaterThan 0
        $objRow[0].ProtectedReason | Should -Be ''
        @($objRaw.Processes | Where-Object { $_.Name -eq 'lsass.exe' })[0].ProtectedReason | Should -Be 'Windows needs this process.'
        @($objRaw.Processes | Where-Object { $_.ProcessId -eq $PID })[0].ProtectedReason | Should -Be 'This process carries the connection of the tool.'
    }

    It 'sends the list block and returns a counted, sorted result' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            [pscustomobject]@{ ReadAt = '2026-12-15T10:00:00Z'; Problems = @(); Detail = @(); Processes = @(
                    [pscustomobject]@{ Name = 'b.exe'; ProcessId = 8 }, [pscustomobject]@{ Name = 'a.exe'; ProcessId = 12 }) }
        }
        $objList = Get-DeviceInspectorProcessList -ComputerName 'WS01' -RecentSeconds 30
        $objList.Count | Should -Be 2
        $objList.Processes[0].Name | Should -Be 'a.exe'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'WS01' -and $ArgumentList[1] -eq 30 }
    }

    It 'throws when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw 'no answer' }
        { Get-DeviceInspectorProcessList -ComputerName 'WS01' } | Should -Throw
    }
}

Describe 'Filter and row text' {
    BeforeAll {
        $script:arrRow = @(
            [pscustomobject]@{ Name = 'CcmExec.exe'; ProcessId = 1234; ExecutablePath = 'C:\Windows\CCM\CcmExec.exe'; CommandLine = '' }
            [pscustomobject]@{ Name = 'notepad.exe'; ProcessId = 77; ExecutablePath = 'C:\Windows\notepad.exe'; CommandLine = 'notepad.exe C:\a[1].txt' }
        )
    }

    It 'matches <Text> in <Count> rows' -ForEach @(
        @{ Text = ''; Count = 2 }, @{ Text = 'ccmexec'; Count = 1 }, @{ Text = '123'; Count = 1 }, @{ Text = '\ccm\'; Count = 1 },
        @{ Text = 'a[1]'; Count = 1 }, @{ Text = '*'; Count = 0 }
    ) {
        @(Select-DeviceInspectorProcess -Process $script:arrRow -Text $Text).Count | Should -Be $Count
    }

    It 'returns nothing for no rows' {
        @(Select-DeviceInspectorProcess -Process @() -Text 'a').Count | Should -Be 0
    }

    It 'writes one row as JSON' {
        (ConvertTo-DeviceInspectorProcessJson -Process $script:arrRow[1] | ConvertFrom-Json).ProcessId | Should -Be 77
    }
}

Describe 'Stop one process' {
    It 'lists the steps and stops nothing in a dry run' {
        $objStarted = Start-TestProcess
        $objRaw = Invoke-StopBlock -DryRun $true -ProcessId $objStarted.ProcessId -Name $objStarted.Name -StartedAt $objStarted.StartedAt
        $objRaw.Succeeded | Should -BeTrue -Because ($objRaw.Summary + ' ' + $objRaw.Detail)
        $objRaw.Steps[-1] | Should -Match '^Dry run: would call Win32_Process\.Terminate'
        $objStarted.Process.HasExited | Should -BeFalse
    }

    It 'stops a process that the test started' {
        $objStarted = Start-TestProcess
        $objRaw = Invoke-StopBlock -DryRun $false -ProcessId $objStarted.ProcessId -Name $objStarted.Name -StartedAt $objStarted.StartedAt
        $objRaw.Succeeded | Should -BeTrue -Because ($objRaw.Summary + ' ' + $objRaw.Detail)
        $objStarted.Process.WaitForExit(5000) | Should -BeTrue
    }

    It 'refuses a reused process ID (<Case>)' -ForEach @(@{ Case = 'start time' }, @{ Case = 'name' }) {
        $objStarted = Start-TestProcess
        $strName = $objStarted.Name
        $strStarted = $objStarted.StartedAt
        if ($Case -eq 'name') { $strName = 'other.exe' } else { $strStarted = '2000-01-01T00:00:00.000000Z' }
        $objRaw = Invoke-StopBlock -DryRun $false -ProcessId $objStarted.ProcessId -Name $strName -StartedAt $strStarted
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'belongs to another process'
        $objStarted.Process.HasExited | Should -BeFalse
    }

    It 'refuses <Name> by the list, with no read' -ForEach @(
        @{ Name = 'lsass.exe'; Id = 700 }, @{ Name = 'svchost.exe'; Id = 900 }, @{ Name = 'System'; Id = 4 }, @{ Name = 'System Idle Process'; Id = 0 }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { }
        $objRaw = Invoke-StopBlock -DryRun $true -ProcessId $Id -Name $Name -StartedAt ''
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'Windows needs'
        Should -Invoke -ModuleName DeviceInspectorCommon Get-CimInstance -Times 0 -Exactly
    }

    It 'refuses a process that Windows marks as critical, in a dry run without the name list' {
        $objCsrss = @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'csrss.exe'")[0]
        $strStarted = $objCsrss.CreationDate.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.ffffffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        $objRaw = Invoke-StopBlock -DryRun $true -ProcessId $objCsrss.ProcessId -Name 'csrss.exe' -StartedAt $strStarted -CriticalImage @('none')
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'as critical|cannot check'
    }

    It 'refuses the process that runs the block' {
        $objSelf = Get-CimInstance -ClassName 'Win32_Process' -Filter ('ProcessId = {0}' -f $PID)
        $strStarted = $objSelf.CreationDate.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.ffffffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        $objRaw = Invoke-StopBlock -DryRun $true -ProcessId $PID -Name $objSelf.Name -StartedAt $strStarted
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'carries the connection'
    }

    It 'says that a process that ended does not run' {
        $objStarted = Start-TestProcess
        $objStarted.Process.Kill()
        $objStarted.Process.WaitForExit(5000) | Should -BeTrue
        $objStarted.Process.Dispose()
        $script:listOwn.Remove($objStarted.Process) | Out-Null
        $objRaw = Invoke-StopBlock -DryRun $false -ProcessId $objStarted.ProcessId -Name $objStarted.Name -StartedAt $objStarted.StartedAt
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'does not run now|another process'
    }

    It 'reports a Terminate return value other than 0' {
        $objStarted = Start-TestProcess
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 2 } }
        $objRaw = Invoke-StopBlock -DryRun $false -ProcessId $objStarted.ProcessId -Name $objStarted.Name -StartedAt $objStarted.StartedAt
        $objRaw.Succeeded | Should -BeFalse
        $objRaw.Summary | Should -Match 'return value 2'
    }

    It 'returns an action record and passes DryRun <DryRun> first' -ForEach @(@{ DryRun = $true }, @{ DryRun = $false }) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('one') } }
        $objResult = Invoke-DeviceInspectorProcessStop -ComputerName 'WS01' -ProcessId 100 -Name 'a.exe' -StartedAt '2026-12-15T10:00:00.000000Z' -DryRun:$DryRun
        $objResult.Action | Should -Be 'Stop process'
        $objResult.Mode | Should -Be $(if ($DryRun) { 'DRY RUN' } else { 'RUN' })
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $DryRun -and $ArgumentList[2] -eq 100 -and $ArgumentList[3] -eq 'a.exe' }
    }

    It 'does not throw when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
        $objResult = Invoke-DeviceInspectorProcessStop -ComputerName 'WS01' -ProcessId 100 -Name 'a.exe' -StartedAt ''
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Not -Match 'WinRM cannot'
    }

    It 'refuses a bad device name and a bad start time' {
        { Invoke-DeviceInspectorProcessStop -ComputerName 'a\b' -ProcessId 1 -Name 'a' -StartedAt '' } | Should -Throw
        { Invoke-DeviceInspectorProcessStop -ComputerName 'WS01' -ProcessId 1 -Name 'a' -StartedAt 'yesterday' } | Should -Throw
    }
}

Describe 'Start a process' {
    It 'starts nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CimMethod { }
            $objRaw = & $script:scriptBlockProcessStart $true 'ping.exe -n 1 127.0.0.1'
            $objRaw.Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'starts a process and gives its ID' {
        $objRaw = & (Get-Module DeviceInspectorCommon) { & $script:scriptBlockProcessStart $false ('{0}\System32\PING.EXE -n 60 127.0.0.1' -f $env:SystemRoot) }
        $objRaw.Succeeded | Should -BeTrue -Because ($objRaw.Summary + ' ' + $objRaw.Detail)
        $objRaw.Steps[-1] -match '^Started process ID (\d+)\.$' | Should -BeTrue
        $script:listOwn.Add((Get-Process -Id ([int]$Matches[1])))
    }

    It 'reports a return value other than 0' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 9; ProcessId = 0 } }
            $objRaw = & $script:scriptBlockProcessStart $false 'x.exe'
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match 'return value 9'
        }
    }

    It 'logs the program path only for <CommandLine>' -ForEach @(
        @{ CommandLine = '"C:\Program Files\a b\tool.exe" /password=hidden'; Program = 'C:\Program Files\a b\tool.exe' }
        @{ CommandLine = 'C:\Program Files\a b\tool.exe -p hidden'; Program = 'C:\Program Files\a b\tool.exe' }
        @{ CommandLine = 'tool.exe hidden'; Program = 'tool.exe' }
        @{ CommandLine = 'C:\tools\run hidden.bat'; Program = 'C:\tools\run' }
        @{ CommandLine = 'C:\Program Files\a b\tool.exe hidden.cmd'; Program = 'C:\Program Files\a b\tool.exe' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ CommandLine = $CommandLine; Program = $Program } {
            param($CommandLine, $Program)
            Mock Get-CimClass { }
            Mock Test-Path { $LiteralPath -eq 'C:\Program Files\a b\tool.exe' }
            $objRaw = & $script:scriptBlockProcessStart $true $CommandLine
            $objRaw.Steps[0] | Should -BeExactly ('Program: {0}' -f $Program)
            $objRaw.Steps -join ' ' | Should -Not -Match 'hidden'
        }
    }

    It 'puts the new process ID on the record' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('Command line: x', 'Started process ID 4321.') } }
        $objResult = Invoke-DeviceInspectorProcessStart -ComputerName 'WS01' -CommandLine 'x'
        $objResult.ProcessId | Should -Be 4321
        $objResult.Action | Should -Be 'Start process'
    }

    It 'refuses an empty command line or a line break' {
        { Invoke-DeviceInspectorProcessStart -ComputerName 'WS01' -CommandLine '  ' } | Should -Throw
        { Invoke-DeviceInspectorProcessStart -ComputerName 'WS01' -CommandLine "a`nb" } | Should -Throw
    }
}
