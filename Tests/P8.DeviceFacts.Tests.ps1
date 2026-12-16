#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strSourceFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P8.DeviceFacts.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    . (Join-Path -Path $PSScriptRoot -ChildPath 'CMStubs.ps1')
    function global:Get-CMDeviceCollectionVariable { param($CollectionId) $null = $CollectionId }
    # Runs a block in the module scope.
    function Invoke-InModule {
        param([scriptblock]$ScriptBlock, [hashtable]$Parameters = @{})
        & (Get-Module -Name DeviceInspectorCommon) {
            param($scriptBlockTest, $hashtableParameter)
            # A new block has no session state of the test file, so it runs in the module.
            . ([scriptblock]::Create($scriptBlockTest.ToString())) @hashtableParameter
        } $ScriptBlock $Parameters
    }

    $script:objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strSourceFile, [ref]$null, [ref]$null)
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
    Remove-CMTestStub
    Remove-Item -Path 'Function:\Get-CMDeviceCollectionVariable' -ErrorAction SilentlyContinue
}

Describe 'Read-only guard' {
    BeforeAll {
        # Everything in the file except the change block and the Set function.
        $script:arrReadNode = @($script:objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -like '$script:scriptBlock*' -and $n.Left.Extent.Text -ne '$script:scriptBlockAgentSettingChange' }, $true)) +
        @($script:objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ne 'Set-DeviceInspectorAgentSetting' }, $true))
        $script:arrReadCommand = @($script:arrReadNode | ForEach-Object { $_.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) })
    }

    It 'covers the read blocks and functions' {
        $script:arrReadNode.Count | Should -BeGreaterOrEqual 11
    }

    It 'calls no command that changes state' {
        $arrBad = @($script:arrReadCommand | ForEach-Object { $_.GetCommandName() } |
                Where-Object { $_ -match '^(Set|Remove|New|Add|Clear|Stop|Start|Restart|Suspend|Resume|Rename|Move|Copy|Enable|Disable|Register|Unregister|Install|Uninstall|Invoke-Expression|Invoke-Wmi|Out-File)' } |
                Where-Object { $_ -notin 'Set-StrictMode', 'New-Object' })
        $arrBad | Should -BeNullOrEmpty
    }

    It 'calls only CIM methods that read' {
        $arrCall = @($script:arrReadCommand | Where-Object { $_.GetCommandName() -eq 'Invoke-CimMethod' })
        $arrCall.Count | Should -BeGreaterThan 0
        foreach ($objCall in $arrCall) {
            $objCall.Extent.Text | Should -Match "-MethodName '(GetAssignedSite|GetConversionStatus|GetKeyProtectors|GetKeyProtectorType|GetOwner)'"
        }
    }

    It 'calls no COM or .NET method that changes state, and sets no COM property' {
        foreach ($objNode in $script:arrReadNode) {
            $arrMember = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true) | ForEach-Object { $_.Member.Extent.Text })
            @($arrMember | Where-Object { $_ -match '^(Set|Delete|Remove|Reset|Repair|Start|Stop|Enable|Disable|ReAssign|MSI)' -and $_ -ne 'SetRange' }) | Should -BeNullOrEmpty
            @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left -is [System.Management.Automation.Language.MemberExpressionAst] }, $true)) | Should -BeNullOrEmpty
        }
    }

    It 'never asks BitLocker for a key or a password' {
        [System.IO.File]::ReadAllText($script:strSourceFile) | Should -Not -Match 'GetKeyProtectorNumericalPassword|GetKeyProtectorExternalKey|GetKeyPackage'
    }

    It 'reads the variable name only from the device' {
        $arrQuery = @([regex]::Matches([System.IO.File]::ReadAllText($script:strSourceFile), "'SELECT [^']*CCM_CollectionVariable'") | ForEach-Object { $_.Value })
        $arrQuery | Should -Be @("'SELECT Name FROM CCM_CollectionVariable'")
    }
}

Describe 'Reads send their block to the device' {
    It '<Name> passes its arguments and returns the output' -ForEach @(
        @{ Name = 'Get-DeviceInspectorHardwareFact'; Count = 0 }
        @{ Name = 'Get-DeviceInspectorClientEvent'; Count = 2 }
        @{ Name = 'Get-DeviceInspectorPowerSetting'; Count = 0 }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Given = @($ArgumentList).Count; Device = $ComputerName } }
        $objResult = Invoke-InModule -ScriptBlock { param($strName) & $strName -ComputerName 'WS01' } -Parameters @{ strName = $Name }
        $objResult.Device | Should -Be 'WS01'
        $objResult.Given | Should -Be $Count
    }

    It 'rejects a device name with a path character' {
        { Invoke-InModule -ScriptBlock { Get-DeviceInspectorHardwareFact -ComputerName 'WS01\x' } } | Should -Throw
    }
}

Describe 'Signed-in user of the hardware read' {
    BeforeEach {
        $script:strP8Console = ''
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } {
            [pscustomobject]@{ DNSHostName = 'WS01'; Domain = 'contoso.com'; PartOfDomain = $true; Manufacturer = 'm'; Model = 'm'; TotalPhysicalMemory = 1; UserName = $script:strP8Console }
        }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } {
            [pscustomobject]@{ Name = 'cpu'; NumberOfCores = 1; NumberOfLogicalProcessors = 2 }
        }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Process' } {
            New-CimInstance -ClassName Win32_Process -ClientOnly -Property @{ Name = 'explorer.exe' }
        }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; Domain = 'CONTOSO'; User = 'remoteuser' } }
    }

    It 'names the user of a remote session when there is no console user' {
        $objResult = Invoke-InModule -ScriptBlock { & $script:scriptBlockHardwareFact -Area 'Computer' }
        $objResult.Computer.SignedInUser | Should -Be 'CONTOSO\remoteuser'
    }

    It 'keeps the other users when one owner read fails' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Process' } {
            New-CimInstance -ClassName Win32_Process -ClientOnly -Property @{ Name = 'explorer.exe' }
            New-CimInstance -ClassName Win32_Process -ClientOnly -Property @{ Name = 'explorer.exe' }
        }
        $script:intP8Owner = 0
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod {
            $script:intP8Owner++
            if ($script:intP8Owner -eq 1) { throw 'Not found' }
            [pscustomobject]@{ ReturnValue = 0; Domain = 'CONTOSO'; User = 'remoteuser' }
        }
        $objResult = Invoke-InModule -ScriptBlock { & $script:scriptBlockHardwareFact -Area 'Computer' }
        $objResult.Computer.SignedInUser | Should -Be 'CONTOSO\remoteuser'
    }

    It 'keeps the console user' {
        $script:strP8Console = 'CONTOSO\console'
        $objResult = Invoke-InModule -ScriptBlock { & $script:scriptBlockHardwareFact -Area 'Computer' }
        $objResult.Computer.SignedInUser | Should -Be 'CONTOSO\console'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }
}

Describe 'Get-DeviceInspectorAgentSetting' {
    It 'adds the share paths and keeps a value that was not read as null' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript {
            @{ SiteCode = 'XYZ'; LogPath = 'C:\Windows\CCM\Logs'; SetupPath = 'C:\Windows\ccmsetup'; CachePath = 'D:\ccmcache'; Problems = @(); ProblemDetail = @() }
        }
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorAgentSetting -ComputerName 'WS01' }
        $objResult.SiteCode | Should -Be 'XYZ'
        $objResult.LogShare | Should -Be '\\WS01\C$\Windows\CCM\Logs'
        $objResult.CacheShare | Should -Be '\\WS01\D$\ccmcache'
        $objResult.HttpPort | Should -BeNullOrEmpty
    }
}

Describe 'Set-DeviceInspectorAgentSetting' {
    It 'rejects <Name> = <Value> before any connection' -ForEach @(
        @{ Name = 'SiteCode'; Value = 'ABCD' }
        @{ Name = 'HttpPort'; Value = '0' }
        @{ Name = 'HttpsPort'; Value = '70000' }
        @{ Name = 'HttpsPort'; Value = 'abc' }
        @{ Name = 'DnsSuffix'; Value = 'a b' }
        @{ Name = 'CachePath'; Value = '\\server\share' }
        @{ Name = 'CachePath'; Value = 'C:\' }
        @{ Name = 'AutoAssignment'; Value = 'yes' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { }
        { Invoke-InModule -ScriptBlock { param($n, $v) Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name $n -Value $v } -Parameters @{ n = $Name; v = $Value } } | Should -Throw '*not valid*'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 0 -Exactly
    }

    It 'sends the dry run flag <DryRun> first, then name and value' -ForEach @(@{ DryRun = $true }, @{ DryRun = $false }) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @(($ArgumentList -join '|')) } }
        $objResult = Invoke-InModule -ScriptBlock { param($d) Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -DryRun:$d } -Parameters @{ d = $DryRun }
        $objResult.Steps[0] | Should -Be ('{0}|HttpsPort|8443' -f $DryRun)
        $objResult.Action | Should -Be 'Agent setting HttpsPort'
    }
}

Describe 'Agent setting with a restart' {
    It 'restarts CcmExec with the block of the services file after the write' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @((@($ArgumentList | Where-Object { [string]$_ -notmatch 'TSManager' } | ForEach-Object { @($_) -join ',' }) -join '|')) } }
        $objResult = Invoke-InModule -ScriptBlock { Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -RestartAgent }
        $objResult.Succeeded | Should -BeTrue
        $objResult.Steps | Should -Be @('False|HttpsPort|8443', 'False|Restart|CcmExec|True|60')
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ScriptBlock.ToString() -match 'Win32_DependentService' }
    }

    It 'does not restart when the write failed' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $false; Summary = 'no'; Steps = @() } }
        $objResult = Invoke-InModule -ScriptBlock { Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -RestartAgent }
        $objResult.Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly
    }

    It 'fails when the service does not restart' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = ($ArgumentList[1] -ne 'Restart'); Summary = 'ok'; Steps = @() } }
        $objResult = Invoke-InModule -ScriptBlock { Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -RestartAgent }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Be 'ok The SMS Agent Host service did not restart. Check the service.'
    }
}

Describe 'Agent setting change block' {
    BeforeAll {
        # The block runs here against mocks. Nothing on this computer is read or written.
        function Invoke-ChangeBlock {
            param([bool]$DryRun, [string]$Name, [string]$Value)
            Invoke-InModule -ScriptBlock {
                param($d, $n, $v)
                & $script:scriptBlockAgentSettingChange $d $n $v
            } -Parameters @{ d = $DryRun; n = $Name; v = $Value }
        }
    }

    BeforeEach {
        $script:intP8Port = 443
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ HttpsPort = $script:intP8Port } }
        Mock -ModuleName DeviceInspectorCommon Set-ItemProperty { $script:intP8Port = $Value }
    }

    It 'writes nothing in a dry run' {
        $objResult = Invoke-ChangeBlock -DryRun $true -Name HttpsPort -Value '8443'
        $objResult.Succeeded | Should -BeTrue
        $objResult.Steps -join ' ' | Should -BeLike '*would set HttpsPort from "443" to "8443"*'
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 0 -Exactly
    }

    It 'writes nothing while the device is busy' {
        $objResult = Invoke-InModule -ScriptBlock { & $script:scriptBlockAgentSettingChange $false 'HttpsPort' '8443' "'a task sequence runs'" }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -BeLike '*Nothing changed: a task sequence runs*'
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 0 -Exactly
    }

    It 'sends the busy check only with a restart of the agent' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @() } }
        $null = Invoke-InModule -ScriptBlock { Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList.Count -eq 3 }
        $null = Invoke-InModule -ScriptBlock { Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -RestartAgent }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 2 -Exactly -ParameterFilter { [string]$ArgumentList[-1] -match 'TSManager' }
    }

    It 'writes and reads again' {
        $objResult = Invoke-ChangeBlock -DryRun $false -Name HttpsPort -Value '8443'
        $objResult.Succeeded | Should -BeTrue
        $objResult.Summary | Should -Be 'HttpsPort is "8443".'
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 1 -Exactly
    }

    It 'skips the write when the value is already set' {
        $objResult = Invoke-ChangeBlock -DryRun $false -Name HttpsPort -Value '443'
        $objResult.Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 0 -Exactly
    }

    It 'fails when the client does not keep the value' {
        Mock -ModuleName DeviceInspectorCommon Set-ItemProperty { }
        $objResult = Invoke-ChangeBlock -DryRun $false -Name HttpsPort -Value '8443'
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -BeLike '*did not keep*'
    }

    It 'gives the client <Given> for the cache path <Value> and checks the folder that it reads back' -ForEach @(
        @{ Value = 'C:\Windows\ccmcache'; Given = 'C:\Windows' }
        @{ Value = 'D:\ccmcache'; Given = 'D:\' }
        @{ Value = 'D:\Cache'; Given = 'D:\Cache' }
    ) {
        $script:strP8Location = 'C:\Old\ccmcache'
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Location = $script:strP8Location } }
        Mock -ModuleName DeviceInspectorCommon New-Object {
            $objInfo = [pscustomobject]@{}
            # The client adds its folder to each path.
            $objInfo | Add-Member -MemberType ScriptProperty -Name Location -Value { $script:strP8Location } -SecondValue {
                param($strPath)
                $script:strP8Given = $strPath
                $script:strP8Location = '{0}\ccmcache' -f $strPath.TrimEnd('\')
            }
            $objManager = [pscustomobject]@{ Info = $objInfo }
            $objManager | Add-Member -MemberType ScriptMethod -Name GetCacheInfo -Value { $this.Info } -PassThru
        } -ParameterFilter { $ComObject -eq 'UIResource.UIResourceMgr' }
        $objResult = Invoke-ChangeBlock -DryRun $false -Name CachePath -Value $Value
        $objResult.Succeeded | Should -BeTrue
        $script:strP8Given | Should -Be $Given
    }

    It 'does not accept a doubled cache folder as the wanted path' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Location = 'C:\Windows\ccmcache\ccmcache' } }
        $objResult = Invoke-ChangeBlock -DryRun $true -Name CachePath -Value 'C:\Windows\ccmcache'
        $objResult.Steps -join ' ' | Should -BeLike '*would set CachePath*'
    }

    It 'puts the raw reason in Detail when the write fails' {
        Mock -ModuleName DeviceInspectorCommon Set-ItemProperty { throw 'raw reason' }
        $objResult = Invoke-ChangeBlock -DryRun $false -Name HttpsPort -Value '8443'
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Not -BeLike '*raw reason*'
        $objResult.Detail -join ' ' | Should -BeLike '*raw reason*'
    }
}

Describe 'Get-DeviceInspectorCollectionVariable' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { 'AppList', 'JoinPassword', 'OnlyOnDevice' }
        Mock -ModuleName DeviceInspectorCommon Connect-InspectorSite { [pscustomobject]@{} }
        Mock -ModuleName DeviceInspectorCommon Disconnect-InspectorSite { }
        Mock -ModuleName DeviceInspectorCommon Get-CMDevice { [pscustomobject]@{ ResourceID = 5 } }
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ CollectionID = 'SMS00001' }; [pscustomobject]@{ CollectionID = 'XYZ00001' } }
        Mock -ModuleName DeviceInspectorCommon Get-CMDeviceCollectionVariable {
            [pscustomobject]@{ Name = 'AppList'; Value = 'app1'; IsMasked = $false }
            [pscustomobject]@{ Name = 'JoinPassword'; Value = 'clear-value'; IsMasked = $false }
            [pscustomobject]@{ Name = 'Hidden'; Value = 'hidden-value'; IsMasked = $true }
            [pscustomobject]@{ Name = 'NoFlag'; Value = 'noflag-value' }
        }
    }

    It 'returns a value only for a variable that is not hidden and not secret by name' {
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorCollectionVariable -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' }
        $objResult.Problems | Should -BeNullOrEmpty
        @($objResult.Variables | Where-Object { $null -ne $_.Value } | ForEach-Object { $_.Value }) | Should -Be @('app1')
        ($objResult.Variables | Where-Object Name -EQ 'JoinPassword').ValueState | Should -Be 'Name looks secret'
        ($objResult.Variables | Where-Object Name -EQ 'Hidden').ValueState | Should -Be 'Hidden on the site'
        ($objResult.Variables | Where-Object Name -EQ 'NoFlag').ValueState | Should -Be 'Hidden on the site'
        ($objResult.Variables | Where-Object Name -EQ 'OnlyOnDevice').ValueState | Should -Be 'Not read'
        ($objResult | ConvertTo-Json -Depth 4) | Should -Not -Match 'clear-value|hidden-value|noflag-value'
        Should -Invoke -ModuleName DeviceInspectorCommon Get-CMDeviceCollectionVariable -Times 1 -Exactly
    }

    It 'lists the names only without a site' {
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorCollectionVariable -ComputerName 'WS01' }
        @($objResult.Variables).Count | Should -Be 3
        @($objResult.Variables | Where-Object { $null -ne $_.Value }) | Should -BeNullOrEmpty
        Should -Invoke -ModuleName DeviceInspectorCommon Connect-InspectorSite -Times 0 -Exactly
    }

    It 'keeps the raw text of a site failure out of Problems' {
        Mock -ModuleName DeviceInspectorCommon Connect-InspectorSite { throw 'raw site text' }
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorCollectionVariable -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' }
        $objResult.Problems -join ' ' | Should -Not -BeLike '*raw site text*'
        $objResult.ProblemDetail -join ' ' | Should -BeLike '*raw site text*'
    }
}

Describe 'Client event read' {
    It 'keeps the client events only' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-WinEvent {
                [pscustomobject]@{ ProviderName = 'Configuration Manager Agent'; Message = 'a'; TimeCreated = Get-Date; LogName = 'Application'; Id = 1; LevelDisplayName = 'Information' }
                [pscustomobject]@{ ProviderName = 'MsiInstaller'; Message = 'other product'; TimeCreated = Get-Date; LogName = 'Application'; Id = 2; LevelDisplayName = 'Information' }
            }
            $objRaw = & $script:scriptBlockClientEvent 1 10
            $objRaw.MatchCount | Should -Be 2
            @($objRaw.Events.EventId | Sort-Object -Unique) | Should -Be 1
        }
    }
}

Describe 'Collection variables of one device record' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { }
        Mock -ModuleName DeviceInspectorCommon Connect-InspectorSite { [pscustomobject]@{} }
        Mock -ModuleName DeviceInspectorCommon Disconnect-InspectorSite { }
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ CollectionID = 'XYZ00001' }; [pscustomobject]@{ CollectionID = 'XYZ00002' } }
        Mock -ModuleName DeviceInspectorCommon Get-CMDeviceCollectionVariable {
            if ($CollectionId -eq 'XYZ00001') { throw 'access denied' }
            [pscustomobject]@{ Name = 'OSDJoinPass'; Value = 'clear-pass'; IsMasked = $false }
            [pscustomobject]@{ Name = 'AdminPW'; Value = 'clear-pw'; IsMasked = $false }
        }
    }

    It 'takes the active record, hides the values with a secret name and goes on after one failure' {
        Mock -ModuleName DeviceInspectorCommon Get-CMDevice {
            [pscustomobject]@{ ResourceID = 1; IsObsolete = $true; IsActive = $false }
            [pscustomobject]@{ ResourceID = 2; IsObsolete = $false; IsActive = $true }
        }
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorCollectionVariable -ComputerName 'ws01.contoso.com' -SiteServer 'sms01' -SiteCode 'XYZ' }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-CMDevice -ParameterFilter { $Name -eq 'ws01' }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-SiteQuery -ParameterFilter { $Query -like '*ResourceID = 2' }
        @($objResult.Variables | Where-Object { $null -ne $_.Value }) | Should -BeNullOrEmpty
        @($objResult.Variables).Count | Should -Be 2
        $objResult.Problems -join ' ' | Should -BeLike '*XYZ00001*'
    }

    It 'reads no collection when two records stay' {
        Mock -ModuleName DeviceInspectorCommon Get-CMDevice { [pscustomobject]@{ ResourceID = 1 }; [pscustomobject]@{ ResourceID = 2 } }
        $objResult = Invoke-InModule -ScriptBlock { Get-DeviceInspectorCollectionVariable -ComputerName 'ws01' -SiteServer 'sms01' -SiteCode 'XYZ' }
        $objResult.Problems -join ' ' | Should -BeLike '*2 device records*'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-SiteQuery -Times 0 -Exactly
    }
}
