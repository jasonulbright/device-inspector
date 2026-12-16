#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between blocks.')]
param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'CMStubs.ps1')
    function global:Remove-CMResource { [CmdletBinding()] param ($ResourceId, [switch]$Force) }
    . (Join-Path -Path $PSScriptRoot -ChildPath 'P20P21.TestHelpers.ps1')
}

AfterAll {
    Remove-CMTestStub
    Remove-Item -LiteralPath 'Function:\global:Remove-CMResource' -ErrorAction SilentlyContinue
    Remove-Module -Name DeviceInspectorCommon -Force
}

Describe 'P21 host list' {
    It 'splits and removes duplicates' {
        $objList = ConvertTo-DeviceInspectorHostList -Text "WS01, ws01;WS02`r`nWS01.contoso.com`tbad*name"
        $objList.Name | Should -Be @('WS02', 'WS01.contoso.com')
        $objList.Duplicate | Should -Be 2
        $objList.Invalid | Should -Be @('bad*name')
    }
    It 'warns over the limit' {
        (ConvertTo-DeviceInspectorHostList -Text 'a b c' -Limit 2).OverLimit | Should -BeTrue
    }
}

Describe 'P21 suffix filter' {
    It 'keeps the names that end with a suffix' {
        $arrIn = @([pscustomobject]@{ Name = 'A - Install' }, [pscustomobject]@{ Name = 'B' })
        @(Select-DeviceInspectorCollectionBySuffix -Collections $arrIn -Suffix '- install').Name | Should -Be 'A - Install'
        @(Select-DeviceInspectorCollectionBySuffix -Collections $arrIn).Count | Should -Be 2
    }
}

Describe 'P21 site functions' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Test-DeviceInspectorConsole { [pscustomobject]@{ Available = $true; Message = '' } }
        Mock -ModuleName DeviceInspectorCommon Connect-InspectorSite { [pscustomobject]@{ } }
        Mock -ModuleName DeviceInspectorCommon Disconnect-InspectorSite { }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
        Mock -ModuleName DeviceInspectorCommon Get-CMDeviceCollection { [pscustomobject]@{ Name = 'Test'; LimitToCollectionID = 'SMS00001' } }
        Mock -ModuleName DeviceInspectorCommon Get-CMDevice { [pscustomobject]@{ ResourceID = 100 } }
        Mock -ModuleName DeviceInspectorCommon Get-CMDeviceCollectionDirectMembershipRule { }
        Mock -ModuleName DeviceInspectorCommon Get-CMCollectionMember { [pscustomobject]@{ IsDirect = $true } }
        Mock -ModuleName DeviceInspectorCommon Add-CMDeviceCollectionDirectMembershipRule { }
        Mock -ModuleName DeviceInspectorCommon Remove-CMDeviceCollectionDirectMembershipRule { }
        Mock -ModuleName DeviceInspectorCommon Invoke-CMCollectionUpdate { }
        Mock -ModuleName DeviceInspectorCommon Invoke-CMClientAction { }
        Mock -ModuleName DeviceInspectorCommon Remove-CMResource { }
        $script:hashtableSite = @{ SiteServer = 'sms01'; SiteCode = 'XYZ' }
    }
    It 'gives a warning without a site and reads nothing' {
        (Get-DeviceInspectorCollectionCatalog -SiteServer '' -SiteCode '').Warning | Should -Not -BeNullOrEmpty
        Should -Invoke -ModuleName DeviceInspectorCommon Connect-InspectorSite -Times 0 -Exactly
    }
    It 'returns the catalog' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ CollectionID = 'XYZ00001'; Name = 'B'; MemberCount = 2; LastMemberChangeTime = $null; Comment = 'c'; LimitToCollectionID = 'SMS00001' } }
        $objCatalog = Get-DeviceInspectorCollectionCatalog @hashtableSite
        $objCatalog.Count | Should -Be 1
        $objCatalog.Collection[0].Comment | Should -Be 'c'
    }
    It 'returns the members with the rule source' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 1; Name = 'WS01'; Domain = 'D'; IsDirect = $false; LastActiveTime = $null } }
        (Get-DeviceInspectorCollectionMemberList @hashtableSite -CollectionId 'XYZ00001').RuleSource | Should -Be 'Other'
    }
    It 'changes nothing in a dry run' {
        $objResult = Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName 'WS01', 'WS02' -CollectionId 'XYZ00001' -Operation Add -DryRun
        $objResult.Result.Status | Should -Be @('Would change', 'Would change')
        Should -Invoke -ModuleName DeviceInspectorCommon Add-CMDeviceCollectionDirectMembershipRule -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CMCollectionUpdate -Times 0 -Exactly
    }
    It 'adds, updates once and notifies each device' {
        $objResult = Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName 'WS01', 'WS02' -CollectionId 'XYZ00001' -Operation Add
        $objResult.Record.Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CMCollectionUpdate -Times 1 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CMClientAction -Times 2 -Exactly
    }
    It 'skips a remove without a direct rule' {
        (Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName 'WS01' -CollectionId 'XYZ00001' -Operation Remove).Result.Status | Should -Be 'Skipped'
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CMDeviceCollectionDirectMembershipRule -Times 0 -Exactly
    }
    It 'refuses a built-in collection and a list over the limit' {
        (Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName 'WS01' -CollectionId 'SMS00001' -Operation Add).Record.Succeeded | Should -BeFalse
        (Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName 'WS01', 'WS02' -CollectionId 'XYZ00001' -Operation Add -Limit 1).Record.Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Connect-InspectorSite -Times 0 -Exactly
    }
    It 'reads the search kind: <Text>' -ForEach @(
        @{ Text = '00-15-5d-01-02-03'; Kind = 'Mac' }, @{ Text = '0015.5d01.0203'; Kind = 'Mac' }, @{ Text = 'WS01'; Kind = 'NameOrSerial' },
        @{ Text = "a' OR 1=1"; Kind = 'Invalid' }, @{ Text = ' '; Kind = 'Empty' }
    ) {
        (ConvertTo-DeviceInspectorSearchTerm -Text $Text).Kind | Should -Be $Kind
    }
    It 'searches the serial number when no name matches' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { }
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 100; SerialNumber = 'SER1' } } -ParameterFilter { $Query -like '*SMS_G_System_PC_BIOS*' }
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 100; Name = 'WS01'; ResourceDomainORWorkgroup = 'D'; LastLogonUserName = 'u'; LastLogonUserDomain = 'D'; MACAddresses = $null } } -ParameterFilter { $Query -like '*FROM SMS_R_System WHERE ResourceID = 100' }
        $objFound = Find-DeviceInspectorDevice @hashtableSite -SearchText 'SER1'
        $objFound.Status | Should -Be 'Found'
        $objFound.MatchedBy | Should -Be 'serial number'
        $objFound.Device.SerialNumber | Should -Be 'SER1'
        $objFound.Device.LastLogonUser | Should -Be 'D\u'
        @($objFound.Device.MacAddress).Count | Should -Be 0
    }
    It 'reports not found and ambiguous' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { }
        (Find-DeviceInspectorDevice @hashtableSite -SearchText 'NOPE').Status | Should -Be 'NotFound'
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 1; Name = 'A'; ResourceDomainORWorkgroup = 'D' }; [pscustomobject]@{ ResourceID = 2; Name = 'A'; ResourceDomainORWorkgroup = 'D' } }
        (Find-DeviceInspectorDevice @hashtableSite -SearchText 'A').Status | Should -Be 'Ambiguous'
    }
    It 'needs a reimage setting with exactly one collection' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { }
        (Set-DeviceInspectorReimageMark @hashtableSite -ComputerName 'WS01' -ReimageNameSuffix '- Reimage' -DryRun).Record.Succeeded | Should -BeFalse
        (Set-DeviceInspectorReimageMark @hashtableSite -ComputerName 'WS01' -DryRun).Record.Summary | Should -Match 'not set'
    }
    It 'adds the device to the reimage collection' {
        $objResult = Set-DeviceInspectorReimageMark @hashtableSite -ComputerName 'WS01' -ReimageCollectionId 'XYZ00009' -DryRun
        $objResult.Record.Action | Should -Be 'Mark for reimage'
        $objResult.Result.Status | Should -Be 'Would change'
    }
    It 'does not delete another record' {
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 100 } }
        (Remove-DeviceInspectorSiteDevice @hashtableSite -ComputerName 'WS01' -ExpectedResourceId 999).Succeeded | Should -BeFalse
        (Remove-DeviceInspectorSiteDevice @hashtableSite -ComputerName 'WS01' -ExpectedResourceId 100 -DryRun).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CMResource -Times 0 -Exactly
    }
    It 'deletes the expected record' {
        $script:intP21Read = 0
        Mock -ModuleName DeviceInspectorCommon Invoke-SiteQuery { $script:intP21Read++; if ($script:intP21Read -eq 1) { [pscustomobject]@{ ResourceID = 100 } } }
        (Remove-DeviceInspectorSiteDevice @hashtableSite -ComputerName 'WS01' -ExpectedResourceId 100).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CMResource -Times 1 -Exactly -ParameterFilter { $ResourceId -eq 100 }
    }
}

Describe 'P20 and P21 guard' {
    It 'changes a device only in a device script block' {
        $arrChange = @('Invoke-CimMethod', 'Remove-CimInstance', 'Set-CimInstance', 'Restart-Service', 'Stop-Service', 'Start-Process', 'Set-ItemProperty', 'Remove-ItemProperty', 'Remove-Item', 'Invoke-Command')
        $arrFile = @(Get-ChildItem -LiteralPath $script:strModuleFolder -Filter '*.ps1' | Where-Object { $_.Name -like 'DeviceInspector.P2[01].*' } | ForEach-Object { $_.Name })
        $arrFile.Count | Should -BeGreaterThan 3
        foreach ($strFile in $arrFile) {
            $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strModuleFolder -ChildPath $strFile), [ref]$null, [ref]$null)
            $arrFunction = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
            foreach ($objFunction in $arrFunction) {
                $arrCall = @($objFunction.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
                @($arrCall | Where-Object { $arrChange -contains $_ }) | Should -BeNullOrEmpty -Because $objFunction.Name
            }
        }
    }
}
