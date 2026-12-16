#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strServiceFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P3.Services.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    InModuleScope DeviceInspectorCommon {
        function script:New-TestService {
            param ($Name, $State = 'Running', $StartMode = 'Auto', $Delayed = $false, $AcceptStop = $true)
            [pscustomobject]@{
                Name = $Name; DisplayName = "$Name display"; Caption = "$Name display"; State = $State; StartMode = $StartMode
                DelayedAutoStart = $Delayed; PathName = "C:\$Name.exe"; StartName = 'LocalSystem'; ProcessId = 1; ExitCode = 0; AcceptStop = $AcceptStop
            }
        }
        function script:New-TestLink {
            param ($Needed, $Needs)
            [pscustomobject]@{ Antecedent = [pscustomobject]@{ Name = $Needed }; Dependent = [pscustomobject]@{ Name = $Needs } }
        }
        # A function comes before the program, so no test runs sc.exe.
        function script:sc.exe {
            $script:listCall.Add($args -join ' ')
            $script:objTarget.StartMode = 'Auto'
            $script:objTarget.DelayedAutoStart = $true
            $global:LASTEXITCODE = 0
        }
        # A CimInstance parameter does not take a test object, so this function replaces the cmdlet.
        function script:Invoke-CimMethod {
            param ($InputObject, $MethodName)
            $script:listCall.Add(('{0} {1}' -f $MethodName, $InputObject.Name))
            $intReturn = 0
            if ($script:hashtableReturn.ContainsKey(('{0} {1}' -f $MethodName, $InputObject.Name))) {
                $intReturn = $script:hashtableReturn[('{0} {1}' -f $MethodName, $InputObject.Name)]
            } else {
                $InputObject.State = if ($MethodName -eq 'StopService') { 'Stopped' } else { 'Running' }
            }
            [pscustomobject]@{ ReturnValue = $intReturn }
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the service read' {
    It 'calls only the listed commands in the read block and the read functions' {
        $arrAllowed = @(
            'Get-CimInstance', 'New-Object', 'Sort-Object', 'Where-Object', 'ForEach-Object', 'Select-Object',
            'Invoke-ActionDeviceScript', 'ConvertTo-Json'
        )
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strServiceFile, [ref]$null, [ref]$null)
        $arrNode = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.AssignmentStatementAst] -and $objNode.Left.Extent.Text -eq '$script:scriptBlockServiceRead' }, $true))
        $arrNode += @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $objNode.Name -in 'Get-DeviceInspectorService', 'Select-DeviceInspectorService', 'ConvertTo-DeviceInspectorServiceJson', 'Get-DeviceInspectorServiceWarning' }, $true))
        $arrNode.Count | Should -Be 5
        foreach ($objNode in $arrNode) {
            $arrCommand = @($objNode.FindAll({ param($objChild) $objChild -is [System.Management.Automation.Language.CommandAst] }, $true))
            foreach ($objCommand in $arrCommand) {
                $strName = $objCommand.GetCommandName()
                if ($null -eq $strName) {
                    # The only unnamed call is the local block that formats a dependency.
                    $objCommand.CommandElements[0].Extent.Text | Should -Be '$scriptBlockLink'
                } else {
                    $arrAllowed | Should -Contain $strName
                }
            }
        }
    }
}

Describe 'Service read on the device' {
    It 'gives each service its role, start type and dependencies' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Service' } {
                New-TestService 'CcmExec' -Delayed $true
                New-TestService 'Winmgmt'
                New-TestService 'RpcSs' -AcceptStop $false
                New-TestService 'Spooler' -StartMode 'Manual' -State 'Stopped'
            }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_DependentService' } {
                New-TestLink 'Winmgmt' 'CcmExec'
                New-TestLink 'RpcSs' 'Winmgmt'
                New-TestLink 'HTTP' 'CcmExec'
            }
            $hashtableRow = @{}
            foreach ($objRow in @(& $script:scriptBlockServiceRead)) { $hashtableRow[$objRow.Name] = $objRow }
            $hashtableRow['CcmExec'].Role | Should -Be 'Client'
            $hashtableRow['CcmExec'].StartType | Should -Be 'Automatic (Delayed Start)'
            $hashtableRow['CcmExec'].RequiredServices.Name | Should -Be @('HTTP', 'Winmgmt')
            $hashtableRow['Winmgmt'].Role | Should -Be 'Prerequisite'
            $hashtableRow['Winmgmt'].DependentServices.Name | Should -Be @('CcmExec')
            $hashtableRow['RpcSs'].Role | Should -Be 'Dependency'
            $hashtableRow['Spooler'].IsClientRelated | Should -BeFalse
            $hashtableRow['Spooler'].StartType | Should -Be 'Manual'
        }
    }
}

Describe 'Get-DeviceInspectorService' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript {
            [pscustomobject]@{ Name = 'CcmExec'; DisplayName = 'SMS Agent Host'; State = 'Running'; IsClientRelated = $true }
            [pscustomobject]@{ Name = 'Spooler'; DisplayName = 'Print Spooler'; State = 'Stopped'; IsClientRelated = $false }
        }
    }

    It 'returns every service sorted by display name' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorService -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeTrue
            $objResult.Services.Name | Should -Be @('Spooler', 'CcmExec')
            $objResult.Summary | Should -Be 'Services: 2. Running: 1.'
        }
    }

    It 'returns the named or the client related services' {
        InModuleScope DeviceInspectorCommon {
            (Get-DeviceInspectorService -ComputerName 'WS01' -Name 'spooler').Services.Name | Should -Be 'Spooler'
            (Get-DeviceInspectorService -ComputerName 'WS01' -ClientRelatedOnly).Services.Name | Should -Be 'CcmExec'
        }
    }

    It 'returns a failed result and does not throw when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorService -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Not -Match 'WinRM cannot'
            $objResult.Detail | Should -Be 'WinRM cannot complete the operation.'
        }
    }
}

Describe 'Filter, copy and warning' {
    BeforeAll {
        $script:arrRow = @(
            [pscustomobject]@{ Name = 'CcmExec'; DisplayName = 'SMS Agent Host'; IsClientRelated = $true }
            [pscustomobject]@{ Name = 'Spooler'; DisplayName = 'Print Spooler'; IsClientRelated = $false }
            [pscustomobject]@{ Name = 'wuauserv'; DisplayName = 'Windows Update'; IsClientRelated = $true }
        )
    }

    It 'filters with a comma list and wildcards' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Row = $script:arrRow } {
            param ($Row)
            @(Select-DeviceInspectorService -Service $Row).Count | Should -Be 3
            @(Select-DeviceInspectorService -Service $Row -Filter 'ccm*, update').Name | Should -Be @('CcmExec', 'wuauserv')
            @(Select-DeviceInspectorService -Service $Row -Filter 'agent host').Name | Should -Be 'CcmExec'
            @(Select-DeviceInspectorService -Service $Row -Filter 'spool?r,,').Name | Should -Be 'Spooler'
            @(Select-DeviceInspectorService -Service $Row -Filter '[x]').Count | Should -Be 0
            @(Select-DeviceInspectorService -Service $Row -ClientRelatedOnly).Name | Should -Be @('CcmExec', 'wuauserv')
        }
    }

    It 'copies one row as an object and more rows as an array' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Row = $script:arrRow } {
            param ($Row)
            (ConvertTo-DeviceInspectorServiceJson -Service $Row[0] | ConvertFrom-Json).Name | Should -Be 'CcmExec'
            ConvertTo-DeviceInspectorServiceJson -Service $Row | Should -Match '^\['
        }
    }

    It 'warns for a stop of CcmExec and for Disabled' {
        InModuleScope DeviceInspectorCommon {
            Get-DeviceInspectorServiceWarning -Name 'CcmExec' -Operation Stop | Should -Match 'no policy'
            Get-DeviceInspectorServiceWarning -Name 'Spooler' -Operation Disabled | Should -Match 'cannot start'
            Get-DeviceInspectorServiceWarning -Name 'Spooler' -Operation Stop | Should -BeNullOrEmpty
        }
    }
}

Describe 'Service action on the device' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:listCall = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $script:hashtableReturn = @{}
            $script:hashtableTest = @{
                Base  = New-TestService 'Base'
                Child = New-TestService 'Child'
                WinRM = New-TestService 'WinRM'
                Fixed = New-TestService 'Fixed' -AcceptStop $false
                Off   = New-TestService 'Off' -State 'Stopped' -StartMode 'Disabled'
            }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Service' } { $script:hashtableTest.Values }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_DependentService' } { New-TestLink 'Base' 'Child' }
        }
    }

    It 'changes nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceAction $true 'Restart' @('Base') $true 1
            $objRaw.Succeeded | Should -BeTrue
            $objRaw.Steps | Should -Be @('Dry run: would stop Child.', 'Dry run: would stop Base.', 'Dry run: would start Base.', 'Dry run: would start Child.')
            $script:listCall.Count | Should -Be 0
        }
    }

    It 'restarts the dependents first down and last up' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceAction $false 'Restart' @('base') $true 1
            $objRaw.Succeeded | Should -BeTrue
            @($script:listCall) | Should -Be @('StopService Child', 'StopService Base', 'StartService Base', 'StartService Child')
        }
    }

    It 'refuses <Case> before any change' -ForEach @(
        @{ Case = 'running dependents'; Operation = 'Stop'; Name = 'Base'; Text = 'need the selection: Child' }
        @{ Case = 'a stop of WinRM'; Operation = 'Restart'; Name = 'WinRM'; Text = 'carries this connection' }
        @{ Case = 'a service that takes no stop'; Operation = 'Stop'; Name = 'Fixed'; Text = 'do not accept a stop' }
        @{ Case = 'a disabled service'; Operation = 'Start'; Name = 'Off'; Text = 'start type Disabled' }
        @{ Case = 'an unknown name'; Operation = 'Stop'; Name = 'Nothing'; Text = 'no service with the name' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Operation = $Operation; Name = $Name; Text = $Text } {
            param ($Operation, $Name, $Text)
            $objRaw = & $script:scriptBlockServiceAction $false $Operation @($Name) $false 1
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match $Text
            $script:listCall.Count | Should -Be 0
        }
    }

    It 'refuses a <Operation> of CcmExec while the device is busy' -ForEach @(
        @{ Operation = 'Stop' }, @{ Operation = 'Restart' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Operation = $Operation } {
            param ($Operation)
            $script:hashtableTest['CcmExec'] = New-TestService 'CcmExec'
            $objRaw = & $script:scriptBlockServiceAction $false $Operation @('CcmExec') $false 1 "'a task sequence runs'"
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match 'Nothing changed: a task sequence runs'
            $script:listCall.Count | Should -Be 0
        }
    }

    It 'does not ask the busy check for a service that the client does not use' {
        InModuleScope DeviceInspectorCommon {
            (& $script:scriptBlockServiceAction $false 'Restart' @('Base') $true 1 "'a task sequence runs'").Succeeded | Should -BeTrue
        }
    }

    It 'sends the busy check with a service action' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('s') } }
        $null = Invoke-DeviceInspectorServiceAction -ComputerName 'WS01' -Name 'CcmExec' -Operation Restart
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { [string]$ArgumentList[-1] -match 'TSManager' }
    }

    It 'starts again what a failed restart stopped' {
        InModuleScope DeviceInspectorCommon {
            $script:hashtableReturn['StopService Base'] = 5
            $objRaw = & $script:scriptBlockServiceAction $false 'Restart' @('Base') $true 1
            $objRaw.Succeeded | Should -BeFalse
            @($script:listCall) | Should -Be @('StopService Child', 'StopService Base', 'StartService Child')
        }
    }

    It 'starts again a service whose stop completes after the wait' {
        InModuleScope DeviceInspectorCommon {
            $script:boolStopped = $false
            $script:listMethod = New-Object -TypeName 'System.Collections.Generic.List[string]'
            Mock Start-Sleep { }
            Mock Invoke-CimMethod { $script:listMethod.Add($MethodName); [pscustomobject]@{ ReturnValue = 0 } }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_DependentService' } { }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Service' } {
                # The first wait sees a stop that does not end. After it, the stop has ended.
                if ($script:listMethod.Count -eq 0) { New-TestService 'Slow' }
                elseif (-not $script:boolStopped) { $script:boolStopped = $true; New-TestService 'Slow' -State 'Stop Pending' }
                elseif ($script:listMethod -contains 'StartService') { New-TestService 'Slow' }
                else { New-TestService 'Slow' -State 'Stopped' }
            }
            $objRaw = & $script:scriptBlockServiceAction $false 'Restart' @('Slow') $false 0
            $objRaw.Succeeded | Should -BeFalse
            @($script:listMethod) | Should -Be @('StopService', 'StartService')
        }
    }

    It 'starts again a service whose stop reports a time-out and ends later' {
        InModuleScope DeviceInspectorCommon {
            $script:intRead = 0
            $script:listMethod = New-Object -TypeName 'System.Collections.Generic.List[string]'
            Mock Start-Sleep { }
            Mock Invoke-CimMethod { $script:listMethod.Add($MethodName); [pscustomobject]@{ ReturnValue = $(if ($MethodName -eq 'StopService') { 7 } else { 0 }) } }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_DependentService' } { }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Service' } {
                # The service still runs after the failed call and stops a few reads later.
                if ($script:listMethod -contains 'StopService') { $script:intRead++ }
                if ($script:listMethod -notcontains 'StartService' -and $script:intRead -ge 3) { New-TestService 'Slow' -State 'Stopped' }
                else { New-TestService 'Slow' }
            }
            $objRaw = & $script:scriptBlockServiceAction $false 'Restart' @('Slow') $false 1
            $objRaw.Succeeded | Should -BeFalse
            @($script:listMethod) | Should -Be @('StopService', 'StartService')
            $script:intRead | Should -BeGreaterOrEqual 3
        }
    }

    It 'counts return value 10 of a start as success when the service runs' {
        InModuleScope DeviceInspectorCommon {
            $script:boolAsked = $false
            Mock Invoke-CimMethod { $script:boolAsked = $true; [pscustomobject]@{ ReturnValue = 10 } }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_DependentService' } { }
            Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Service' } {
                if ($script:boolAsked) { New-TestService 'Late' } else { New-TestService 'Late' -State 'Stopped' }
            }
            (& $script:scriptBlockServiceAction $false 'Start' @('Late') $false 1).Succeeded | Should -BeTrue
        }
    }

    It 'reports a service that does not reach the state' {
        InModuleScope DeviceInspectorCommon {
            $script:hashtableReturn['StopService Child'] = 0
            $objRaw = & $script:scriptBlockServiceAction $false 'Stop' @('Child') $false 1
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Steps[-1] | Should -Match 'did not reach the state Stopped'
        }
    }
}

Describe 'Start type change on the device' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:objTarget = New-TestService 'Test' -StartMode 'Manual'
            $script:listCall = New-Object -TypeName 'System.Collections.Generic.List[string]'
            Mock Get-CimInstance { $script:objTarget, (New-TestService 'WinRM') }
        }
    }

    It 'changes nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceStartType $true @('Test') 'Disabled'
            $objRaw.Succeeded | Should -BeTrue
            $objRaw.Steps | Should -Be 'Dry run: would change the start type of Test from Manual to Disabled.'
            $script:listCall.Count | Should -Be 0
        }
    }

    It 'sets a delayed automatic start and reads it back' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceStartType $false @('Test') 'AutomaticDelayedStart'
            $objRaw.Succeeded | Should -BeTrue
            @($script:listCall) | Should -Be 'config Test start= delayed-auto'
        }
    }

    It 'fails when the start type reads back as another value' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceStartType $false @('Test') 'Disabled'
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Steps[-1] | Should -Match 'reads back as AutomaticDelayedStart'
        }
    }

    It 'does not disable WinRM' {
        InModuleScope DeviceInspectorCommon {
            (& $script:scriptBlockServiceStartType $false @('WinRM') 'Disabled').Succeeded | Should -BeFalse
            $script:listCall.Count | Should -Be 0
        }
    }
}

Describe 'Change functions' {
    It 'passes the dry run first, then the arguments' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('one') } }
        InModuleScope DeviceInspectorCommon {
            $objResult = Invoke-DeviceInspectorServiceAction -ComputerName 'WS01' -Name 'A', 'B' -Operation Stop -DryRun
            $objResult.Mode | Should -Be 'DRY RUN'
            $objResult.Action | Should -Be 'Stop service A, B'
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter {
                $ArgumentList.Count -eq 6 -and $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq 'Stop' -and $ArgumentList[2].Count -eq 2
            }
            $objResult = Invoke-DeviceInspectorServiceStartTypeChange -ComputerName 'WS01' -Name 'A' -StartType Manual
            $objResult.Mode | Should -Be 'RUN'
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter {
                $ArgumentList.Count -eq 3 -and $ArgumentList[0] -eq $false -and $ArgumentList[2] -eq 'Manual'
            }
        }
    }

    It 'refuses a service name with a wildcard or a quote' {
        InModuleScope DeviceInspectorCommon {
            { Invoke-DeviceInspectorServiceAction -ComputerName 'WS01' -Name 'a*' -Operation Stop } | Should -Throw
            { Invoke-DeviceInspectorServiceStartTypeChange -ComputerName 'WS01' -Name 'a"b' -StartType Manual } | Should -Throw
        }
    }
}
