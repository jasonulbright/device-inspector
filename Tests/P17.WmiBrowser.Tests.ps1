#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# WMI browser and named queries (Module\DeviceInspector.P17.*.ps1). The files are
# dot-sourced into the module. No test reaches another device: the connection function
# runs the script block here, and the reads are of standard classes of this computer or
# of mocked instances.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P17.WmiBrowser.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    InModuleScope DeviceInspectorCommon {
        # A client-only instance with the given properties; names in Key are key properties.
        function script:New-TestInstance {
            param ([string]$ClassName, [System.Collections.IDictionary]$Property, [string[]]$Key = @())
            $objInstance = New-Object -TypeName 'Microsoft.Management.Infrastructure.CimInstance' -ArgumentList $ClassName
            foreach ($strName in $Property.Keys) {
                $objFlag = [Microsoft.Management.Infrastructure.CimFlags]::None
                if ($Key -contains $strName) { $objFlag = [Microsoft.Management.Infrastructure.CimFlags]::Key }
                $objInstance.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create($strName, $Property[$strName], $objFlag))
            }
            $objInstance
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the P17 reads' {
    It 'runs no command or method that changes state in the read script blocks' {
        $arrAllowed = 'Get-CimInstance', 'Get-CimClass', 'ForEach-Object', 'Where-Object', 'Select-Object', 'Sort-Object', 'New-Object'
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrBlock = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -like '$script:scriptBlockRead*' }, $true))
        $arrBlock.Count | Should -Be 2
        foreach ($objNode in $arrBlock) {
            $arrCommand = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrCommand | Where-Object { $arrAllowed -notcontains $_ }) | Should -BeNullOrEmpty
            $arrMember = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true) | ForEach-Object { $_.Member.Extent.Text })
            @($arrMember | Where-Object { $_ -match '^(Set|Create[^d]|Delete|Remove|Put|Invoke)' -and $_ -ne 'Create' }) | Should -BeNullOrEmpty
        }
    }

    It 'uses no command that changes state anywhere in the file' {
        Get-Content -LiteralPath $script:strFile -Raw | Should -Not -Match '(Invoke-CimMethod|Set-CimInstance|Remove-CimInstance|New-CimInstance|Invoke-WmiMethod|Get-WmiObject)'
    }
}

Describe 'WMI browser on standard classes of this computer' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
        }
    }

    It 'lists classes of a namespace' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorWmiClass -ComputerName 'localhost' -Namespace 'root\cimv2'
            $objResult.Problems.Count | Should -Be 0
            $objResult.Items | Should -Contain 'Win32_OperatingSystem'
        }
    }

    It 'returns the first instances with name, type, value and path, and says when more exist' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorWmiInstance -ComputerName 'localhost' -Namespace 'root\cimv2' -ClassName 'Win32_Service' -Maximum 3
            $objResult.Count | Should -Be 3
            $objResult.Truncated | Should -BeTrue
            $objRow = $objResult.Items[0]
            ($objRow.Properties | Where-Object Name -EQ 'Name').IsKey | Should -BeTrue
            ($objRow.Properties | Where-Object Name -EQ 'Started').Type | Should -Be 'Boolean'
            $objRow.Path | Should -BeLike ('\\*\root\cimv2:Win32_Service.Name="{0}"' -f $objRow.Label)
        }
    }

    It 'reads one instance again and builds a snippet that returns it' {
        InModuleScope DeviceInspectorCommon {
            $objList = Get-DeviceInspectorWmiInstance -ComputerName 'localhost' -Namespace 'root\cimv2' -ClassName 'Win32_Service' -Maximum 5000
            $objRow = $objList.Items | Where-Object Label -EQ 'Winmgmt'
            $objDetail = Get-DeviceInspectorWmiInstanceDetail -Instance $objRow
            $objDetail.Problems.Count | Should -Be 0
            $objDetail.Item.Label | Should -Be 'Winmgmt'
            $strSnippet = Get-DeviceInspectorWmiSnippet -Instance $objRow
            $strSnippet | Should -Be "Get-CimInstance -ComputerName 'localhost' -Namespace 'root\cimv2' -ClassName 'Win32_Service' -Filter 'Name = `"Winmgmt`"'"
        }
    }

    It 'says that a gone instance is not there' {
        InModuleScope DeviceInspectorCommon {
            $objRow = [pscustomobject]@{ ComputerName = 'localhost'; Namespace = 'root\cimv2'; ClassName = 'Win32_Service'; Keys = @([pscustomobject]@{ Name = 'Name'; Text = 'NoSuchService01'; Type = 'String' }) }
            $objDetail = Get-DeviceInspectorWmiInstanceDetail -Instance $objRow
            $objDetail.Item | Should -BeNullOrEmpty
            $objDetail.Problems[0] | Should -BeLike '*not on the device*'
        }
    }

    It 'names a missing namespace and a missing class' {
        InModuleScope DeviceInspectorCommon {
            (Get-DeviceInspectorWmiInstance -ComputerName 'localhost' -Namespace 'root\NoSuchSpace' -ClassName 'Win32_Service').Problems[0] | Should -BeLike '*namespace*'
            (Get-DeviceInspectorWmiInstance -ComputerName 'localhost' -Namespace 'root\cimv2' -ClassName 'NoSuch_Class').Problems[0] | Should -BeLike '*class*'
        }
    }

    It 'refuses a name outside its pattern before it connects: <Namespace> <ClassName>' -ForEach @(
        @{ Namespace = 'root\cimv2:Win32_Process'; ClassName = 'Win32_Service' }
        @{ Namespace = '\\other\root\cimv2'; ClassName = 'Win32_Service' }
        @{ Namespace = 'root\..\x'; ClassName = 'Win32_Service' }
        @{ Namespace = 'root/cimv2'; ClassName = 'Win32_Service' }
        @{ Namespace = 'root\cimv2'; ClassName = "Win32_Service WHERE Name='x'" }
        @{ Namespace = 'root\cimv2'; ClassName = "Win32_Service`n" }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Ns = $Namespace; Cn = $ClassName } {
            { Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace $Ns -ClassName $Cn } | Should -Throw
            Should -Invoke Invoke-ActionDeviceScript -Times 0 -Exactly
        }
    }

    It 'gives a row as a JSON object' {
        InModuleScope DeviceInspectorCommon {
            $objRow = (Get-DeviceInspectorWmiInstance -ComputerName 'localhost' -Namespace 'root\cimv2' -ClassName 'Win32_OperatingSystem').Items[0]
            $objJson = ConvertTo-DeviceInspectorWmiJson -Instance $objRow | ConvertFrom-Json
            $objJson.Version | Should -Be ([string](Get-CimInstance -ClassName Win32_OperatingSystem).Version)
        }
    }

    It 'runs every built-in query of the standard namespace' {
        InModuleScope DeviceInspectorCommon {
            foreach ($objQuery in @(Get-DeviceInspectorAdhocQuery | Where-Object Namespace -EQ 'root\cimv2')) {
                $objResult = Invoke-DeviceInspectorAdhocQuery -ComputerName 'localhost' -Name $objQuery.Name
                $objResult.Problems.Count | Should -Be 0 -Because $objQuery.Name
                if ($objQuery.Name -ne 'CurrentUser') {
                    $objResult.Items.Count | Should -Be 1 -Because $objQuery.Name
                }
            }
        }
    }
}

Describe 'Classes that repair MSI products' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            # No test may read these classes for real.
            Mock Get-CimInstance { }
        }
    }

    It 'refuses <Name> before it connects' -ForEach @(@{ Name = 'Win32_Product' }, @{ Name = 'win32_product' }, @{ Name = 'CIM_Product' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            $objResult = Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\cimv2' -ClassName $Name
            $objResult.Items.Count | Should -Be 0
            $objResult.Problems[0] | Should -BeLike '*Uninstall registry keys*'
            $objRow = [pscustomobject]@{ ComputerName = 'WS01'; Namespace = 'root\cimv2'; ClassName = $Name; Keys = @() }
            (Get-DeviceInspectorWmiInstanceDetail -Instance $objRow).Problems[0] | Should -BeLike '*Uninstall registry keys*'
            $objQuery = [pscustomobject]@{ Name = 'Mine'; Namespace = 'root\cimv2'; ClassName = $Name; Property = @('Name') }
            (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'Mine' -Definition $objQuery).Problems[0] | Should -BeLike '*Uninstall registry keys*'
            Should -Invoke Invoke-ActionDeviceScript -Times 0 -Exactly
        }
    }

    It 'refuses <Name> on the device, without a read of it' -ForEach @(
        @{ Name = 'Win32_SoftwareElement' }, @{ Name = 'Win32_SoftwareFeature' }, @{ Name = 'CIM_SoftwareElement' }, @{ Name = 'Win32_MSIResource' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            $objResult = Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\cimv2' -ClassName $Name
            $objResult.Problems[0] | Should -BeLike '*repair the installed MSI products*'
            Should -Invoke Get-CimInstance -Times 0 -Exactly
        }
    }

    It 'reads a class of another provider' {
        InModuleScope DeviceInspectorCommon {
            (Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\cimv2' -ClassName 'Win32_Service').Problems.Count | Should -Be 0
            Should -Invoke Get-CimInstance -Times 1 -Exactly
        }
    }
}

Describe 'Secrets, escaping and the query list' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
        }
    }

    It 'hides secret values on the device' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                New-TestInstance -ClassName 'CCM_NetworkAccessAccount' -Property ([ordered]@{ SiteSettingsKey = 'k'; NetworkAccessUsername = 'user-blob'; NetworkAccessPassword = 'pass-blob'; Blob = '<PolicySecret Version="1">abc</PolicySecret>' }) -Key 'SiteSettingsKey'
                New-TestInstance -ClassName 'Other' -Property ([ordered]@{ Name = 'MyPassword'; Value = 'value-blob' }) -Key 'Name'
            }
            $objResult = Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\ccm' -ClassName 'CCM_NetworkAccessAccount'
            $strAll = ConvertTo-DeviceInspectorWmiJson -Instance $objResult.Items
            $strAll | Should -Not -Match '(user-blob|pass-blob|value-blob|PolicySecret)'
            $strAll | Should -Match '\(hidden\)'
        }
    }

    It 'hides the value of a collection variable' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestInstance -ClassName 'CCM_CollectionVariable' -Property ([ordered]@{ Name = 'Site'; Value = 'encoded-blob' }) -Key 'Name' }
            $objRow = (Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_CollectionVariable').Items[0]
            ($objRow.Properties | Where-Object Name -EQ 'Value').Value | Should -Be '(hidden)'
        }
    }

    It 'joins a list value and escapes key values in the path and the snippet' {
        InModuleScope DeviceInspectorCommon {
            $script:strTestValue = 'a\b"c''; Remove-Item x; ''' + [string][char]0x2019 + '; y'
            Mock Get-CimInstance { New-TestInstance -ClassName 'T_Class' -Property ([ordered]@{ Id = $script:strTestValue; List = [string[]]@('one', 'two'); Number = [uint32]5 }) -Key 'Id', 'Number' }
            $objRow = (Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\cimv2' -ClassName 'T_Class').Items[0]
            ($objRow.Properties | Where-Object Name -EQ 'List').Value | Should -Be 'one; two'
            $objRow.Path | Should -BeLike '*:T_Class.Id="a\\b\"c*",Number=5'

            $strSnippet = Get-DeviceInspectorWmiSnippet -Instance $objRow
            $arrError = $null
            $objAst = [System.Management.Automation.Language.Parser]::ParseInput($strSnippet, [ref]$null, [ref]$arrError)
            @($arrError).Count | Should -Be 0
            $arrCommand = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true))
            $arrCommand.Count | Should -Be 1
            $strFilter = $arrCommand[0].CommandElements[-1].Value
            $strFilter | Should -Be ('Id = "{0}" AND Number = 5' -f $script:strTestValue.Replace('\', '\\').Replace('"', '\"'))
        }
    }

    It 'has the sixteen built-in queries with valid names' {
        InModuleScope DeviceInspectorCommon {
            $arrQuery = @(Get-DeviceInspectorAdhocQuery)
            $arrQuery.Count | Should -Be 16
            @($arrQuery.Name | Select-Object -Unique).Count | Should -Be 16
            foreach ($objQuery in $arrQuery) {
                $objQuery.Namespace | Should -Match $script:strWmiNamespacePattern
                $objQuery.ClassName | Should -Match $script:strWmiClassPattern
                Get-DeviceInspectorWmiNamespace | Should -Contain $objQuery.Namespace
            }
        }
    }

    It 'keeps only the instance that the query names, and runs an added query' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                New-TestInstance -ClassName 'InventoryActionStatus' -Property ([ordered]@{ InventoryActionID = '{00000000-0000-0000-0000-000000000001}'; LastCycleStartedDate = 'hw'; LastReportDate = 'r' }) -Key 'InventoryActionID'
                New-TestInstance -ClassName 'InventoryActionStatus' -Property ([ordered]@{ InventoryActionID = '{00000000-0000-0000-0000-000000000002}'; LastCycleStartedDate = 'sw'; LastReportDate = 'r' }) -Key 'InventoryActionID'
            }
            (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'LastSWInv').Text | Should -Be 'sw, r'
            (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'LastDDR').Text | Should -Be 'No value on the device.'
            $objAdded = [pscustomobject]@{ Name = 'Mine'; Namespace = 'root\cimv2'; ClassName = 'InventoryActionStatus'; Property = @('LastCycleStartedDate') }
            (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'Mine' -Definition $objAdded).Items.Count | Should -Be 2
            Mock Get-CimInstance { New-TestInstance -ClassName 'Win32_ComputerSystem' -Property ([ordered]@{ Name = 'WS01'; UserName = ''; PasswordRequired = $true }) -Key 'Name' }
            (Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'CurrentUser').Text | Should -Be 'No value on the device.'
            $objFlag = (Get-DeviceInspectorWmiInstance -ComputerName 'WS01' -Namespace 'root\cimv2' -ClassName 'Win32_ComputerSystem').Items[0]
            ($objFlag.Properties | Where-Object Name -EQ 'PasswordRequired').Value | Should -BeTrue
            { Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'Missing' } | Should -Throw
            $objAdded.ClassName = 'a b'
            { Invoke-DeviceInspectorAdhocQuery -ComputerName 'WS01' -Name 'Mine' -Definition $objAdded } | Should -Throw
        }
    }
}
