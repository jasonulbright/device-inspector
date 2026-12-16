#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Test values only.')]
param ()

# Pack policy, trust, inventory, install, check and secrets. No test reads the machine policy
# of the test computer: the policy, the path check and the elevation are mocked. The signature
# tests replace only the signature read. Nothing reaches a device.

BeforeDiscovery {
    # DPAPI has no user key in a network logon (group S-1-5-2), for example a WinRM session.
    $script:boolNetworkLogon = [bool](@([System.Security.Principal.WindowsIdentity]::GetCurrent().Groups | ForEach-Object { $_.Value }) -contains 'S-1-5-2')
}

BeforeDiscovery {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

# The tests call private functions and mock calls inside the module.
InModuleScope -ModuleName DeviceInspectorCommon {

BeforeAll {
    function New-TestPack([string]$Root, [string]$Name = 'Test Pack', [object[]]$Action, [hashtable]$Extra = @{}) {
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $Root -ChildPath 'actions') -Force
        Set-Content -LiteralPath (Join-Path -Path $Root -ChildPath 'actions\get.ps1') -Value "'hello'" -Encoding Ascii
        if ($null -eq $Action) { $Action = @(@{ name = 'Get'; category = 'Read'; scriptFile = 'actions/get.ps1' }) }
        $hashtableManifest = @{ schemaVersion = 1; name = $Name; version = '1.0'; actions = @($Action) }
        foreach ($strKey in $Extra.Keys) { $hashtableManifest[$strKey] = $Extra[$strKey] }
        ConvertTo-Json -InputObject $hashtableManifest -Depth 6 | Set-Content -LiteralPath (Join-Path -Path $Root -ChildPath 'pack.json') -Encoding UTF8
        New-DeviceInspectorPackInventory -Path $Root
    }
    function New-TestPolicy([string[]]$Hash = @(), [string[]]$Publisher = @()) {
        ConvertTo-DeviceInspectorPackPolicy -Enabled $true -PackHash $Hash -Publisher $Publisher
    }
    function New-TestSignature([string]$Status = 'NotSigned', [string]$Leaf = '', [string]$Subject = '', [string[]]$Chain = @(), [bool]$Stamp = $false) {
        [pscustomobject]@{ Status = $Status; LeafSha256 = $Leaf; Subject = $Subject; ChainSha256 = $Chain; Timestamped = $Stamp }
    }
    $script:strA = 'A' * 64
    $script:strB = 'B' * 64
}

Describe 'Machine policy' {
    It 'is disabled when it is absent, off or empty' {
        (ConvertTo-DeviceInspectorPackPolicy -Present $false).Enabled | Should -BeFalse
        (ConvertTo-DeviceInspectorPackPolicy -Enabled $false -PackHash $script:strA).Enabled | Should -BeFalse
        (ConvertTo-DeviceInspectorPackPolicy -Enabled $true).Enabled | Should -BeFalse
    }

    It 'reads publisher and hash entries' {
        $objPolicy = New-TestPolicy -Hash ('{0};expires:2999-01-01' -f $script:strA) -Publisher ('leaf:{0}' -f $script:strB), ('issuer:{0};subject:CN=Contoso' -f $script:strA)
        $objPolicy.Enabled | Should -BeTrue
        @($objPolicy.Publishers).Count | Should -Be 2
        @($objPolicy.PackHashes)[0].Expires.Year | Should -Be 2999
    }

    It 'disables all packs for the wrong entry <_>' -ForEach @(
        'leaf:12', 'thumb:AA', 'leaf', ('issuer:' + ('A' * 64)), ('leaf:' + ('A' * 64) + ';subject:CN=x'),
        ('leaf:' + ('A' * 64) + ';expires:soon'), ('leaf:' + ('A' * 64) + ';leaf:' + ('A' * 64))
    ) {
        $objPolicy = New-TestPolicy -Hash $script:strA -Publisher $_
        $objPolicy.Enabled | Should -BeFalse
        @($objPolicy.PackHashes).Count | Should -Be 0
    }

    It 'disables all packs for a wrong hash entry' {
        (New-TestPolicy -Hash $script:strA, 'abc').Enabled | Should -BeFalse
    }
}

Describe 'Trust decision' {
    BeforeAll {
        $script:objAbsent = ConvertTo-DeviceInspectorPackPolicy -Present $false
    }

    It 'trusts the pinned hash and refuses another one' {
        $objPolicy = New-TestPolicy -Hash $script:strA
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature)).TrustedBy | Should -Be 'Hash'
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strB -Signature (New-TestSignature)).Trusted | Should -BeFalse
    }

    It 'refuses an expired pin' {
        $objPolicy = New-TestPolicy -Hash ('{0};expires:2000-01-01' -f $script:strA)
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature)).Trusted | Should -BeFalse
    }

    It 'refuses a signature mismatch even with a pinned hash' {
        $objPolicy = New-TestPolicy -Hash $script:strA
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'HashMismatch')).Trusted | Should -BeFalse
    }

    It 'trusts an allowed publisher only with a valid signature' {
        $objPolicy = New-TestPolicy -Publisher ('leaf:' + $script:strB)
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'Valid' -Leaf $script:strB)).TrustedBy | Should -Be 'Signature'
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'Valid' -Leaf $script:strA)).Trusted | Should -BeFalse
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'UnknownError' -Leaf $script:strB)).Trusted | Should -BeFalse
    }

    It 'matches an issuer entry on issuer and subject' {
        $objPolicy = New-TestPolicy -Publisher ('issuer:{0};subject:CN=Contoso' -f $script:strA)
        $objGood = New-TestSignature -Status 'Valid' -Leaf $script:strB -Subject 'CN=Contoso' -Chain $script:strA
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature $objGood).Trusted | Should -BeTrue
        $objOther = New-TestSignature -Status 'Valid' -Leaf $script:strB -Subject 'CN=Other' -Chain $script:strA
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature $objOther).Trusted | Should -BeFalse
    }

    It 'requires a timestamp when the policy says so' {
        $objPolicy = ConvertTo-DeviceInspectorPackPolicy -Enabled $true -RequireTimestamp $true -Publisher ('leaf:' + $script:strB)
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'Valid' -Leaf $script:strB)).Trusted | Should -BeFalse
        (Test-DeviceInspectorPackTrust -Policy $objPolicy -InventorySha256 $script:strA -Signature (New-TestSignature -Status 'Valid' -Leaf $script:strB -Stamp $true)).Trusted | Should -BeTrue
    }

    It 'allows authoring only for the given hash, without policy, elevation and default root' {
        $hashtableCall = @{ Policy = $script:objAbsent; InventorySha256 = $script:strA; Signature = (New-TestSignature) }
        (Test-DeviceInspectorPackTrust @hashtableCall -AuthoringSha256 $script:strA).TrustedBy | Should -Be 'Authoring'
        (Test-DeviceInspectorPackTrust @hashtableCall).Trusted | Should -BeFalse
        (Test-DeviceInspectorPackTrust @hashtableCall -AuthoringSha256 $script:strB).Trusted | Should -BeFalse
        (Test-DeviceInspectorPackTrust @hashtableCall -AuthoringSha256 $script:strA -Elevated $true).Trusted | Should -BeFalse
        (Test-DeviceInspectorPackTrust @hashtableCall -AuthoringSha256 $script:strA -DefaultRoot $true).Trusted | Should -BeFalse
        $hashtableCall['Policy'] = New-TestPolicy -Hash $script:strB
        (Test-DeviceInspectorPackTrust @hashtableCall -AuthoringSha256 $script:strA).Trusted | Should -BeFalse
    }
}

Describe 'Access list rules' {
    BeforeAll {
        function New-TestDescriptor([string]$Sddl) { New-Object -TypeName 'System.Security.AccessControl.RawSecurityDescriptor' -ArgumentList $Sddl }
    }

    It 'accepts an administrator folder that users can read' {
        Test-DeviceInspectorPackSecurity -Descriptor (New-TestDescriptor 'O:BAD:P(A;;FA;;;BA)(A;;FA;;;SY)(A;;0x1200a9;;;BU)') | Should -Be ''
    }

    It 'refuses <Name>' -ForEach @(
        @{ Name = 'a user who can write'; Sddl = 'O:BAD:P(A;;FA;;;BA)(A;;0x1301bf;;;BU)' }
        @{ Name = 'a user owner'; Sddl = 'O:BUD:P(A;;FA;;;BA)' }
        @{ Name = 'no access list'; Sddl = 'O:BA' }
    ) {
        Test-DeviceInspectorPackSecurity -Descriptor (New-TestDescriptor $Sddl) | Should -Not -Be ''
    }

    It 'lets a folder above the pack accept new items but no delete' {
        Test-DeviceInspectorPackSecurity -Ancestor -Descriptor (New-TestDescriptor 'O:SYD:P(A;;FA;;;BA)(A;;0x100116;;;BU)') | Should -Be ''
        Test-DeviceInspectorPackSecurity -Ancestor -Descriptor (New-TestDescriptor 'O:SYD:P(A;;0x40;;;BU)') | Should -Not -Be ''
    }

    It 'accepts the own user only when a user is given' {
        $strSid = 'S-1-5-21-1-2-3-1001'
        $objDescriptor = New-TestDescriptor "O:${strSid}D:P(A;;FA;;;${strSid})"
        Test-DeviceInspectorPackSecurity -Descriptor $objDescriptor -UserSid $strSid | Should -Be ''
        Test-DeviceInspectorPackSecurity -Descriptor $objDescriptor | Should -Not -Be ''
    }
}

Describe 'Inventory' {
    It 'refuses the path <_>' -ForEach @('..\x', '../x', 'a//b', 'C:/x', 'con.ps1', 'a/b.', 'a*', 'a/ b') {
        Test-DeviceInspectorPackRelativePath -Path $_ | Should -BeFalse
    }

    It 'is never code: a line that is not a comment is refused' {
        { ConvertFrom-DeviceInspectorPackInventory -Text "#deviceinspector-pack 1`r`nRemove-Item x`r`n" } | Should -Throw
    }

    It 'must list pack.json' {
        { ConvertFrom-DeviceInspectorPackInventory -Text ("#deviceinspector-pack 1`r`n#file {0} 1 a.ps1" -f $script:strA) } | Should -Throw
    }
}

Describe 'Pack content' {
    BeforeEach {
        $script:strRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $script:objMade = New-TestPack -Root $script:strRoot
        $script:objPolicy = New-TestPolicy -Hash $script:objMade.InventorySha256
        Mock Get-DeviceInspectorPackPolicy { $script:objPolicy }
        Mock Test-DeviceInspectorPackPath { '' }
    }

    It 'returns the content of a trusted pack' {
        $objPack = Read-DeviceInspectorPackContent -Path $script:strRoot
        $objPack.Trusted | Should -BeTrue
        $objPack.TrustedBy | Should -Be 'Hash'
        ConvertFrom-DeviceInspectorPackText -Byte $objPack.Files['actions/get.ps1'] | Should -Match 'hello'
    }

    It 'gives no content when a file changed' {
        Set-Content -LiteralPath (Join-Path -Path $script:strRoot -ChildPath 'actions\get.ps1') -Value "'other'" -Encoding Ascii
        $objPack = Read-DeviceInspectorPackContent -Path $script:strRoot
        $objPack.Trusted | Should -BeFalse
        $objPack.Files.Count | Should -Be 0
    }

    It 'refuses a file that the inventory does not list' {
        Set-Content -LiteralPath (Join-Path -Path $script:strRoot -ChildPath 'actions\extra.ps1') -Value "'x'"
        (Read-DeviceInspectorPackContent -Path $script:strRoot).Trusted | Should -BeFalse
    }

    It 'refuses a new inventory that the policy does not hold' {
        Set-Content -LiteralPath (Join-Path -Path $script:strRoot -ChildPath 'actions\get.ps1') -Value "'other'" -Encoding Ascii
        $null = New-DeviceInspectorPackInventory -Path $script:strRoot
        $objPack = Read-DeviceInspectorPackContent -Path $script:strRoot
        $objPack.Trusted | Should -BeFalse
        $objPack.Reason | Should -Match 'not signed'
    }

    It 'gives no content when a path is not safe' {
        Mock Test-DeviceInspectorPackPath { 'not safe' }
        (Read-DeviceInspectorPackContent -Path $script:strRoot).Trusted | Should -BeFalse
    }

    It 'never marks content as trusted with ContentOnly' {
        $objPack = Read-DeviceInspectorPackContent -Path $script:strRoot -ContentOnly
        $objPack.Trusted | Should -BeFalse
        $objPack.Files.Count | Should -Be 2
    }

    It 'installs, replaces, and keeps the old pack on a failure' {
        $strTarget = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $strTarget
        (Install-DeviceInspectorPack -Source $script:strRoot -PackRoot $strTarget).Replaced | Should -BeFalse
        (Install-DeviceInspectorPack -Source $script:strRoot -PackRoot $strTarget).Replaced | Should -BeTrue
        $script:objPolicy = New-TestPolicy -Hash $script:strB
        { Install-DeviceInspectorPack -Source $script:strRoot -PackRoot $strTarget } | Should -Throw
        $script:objPolicy = New-TestPolicy -Hash $script:objMade.InventorySha256
        Mock Test-DeviceInspectorPackPath { 'not safe' }
        { Install-DeviceInspectorPack -Source $script:strRoot -PackRoot $strTarget } | Should -Throw
        @(Get-ChildItem -LiteralPath $strTarget).Name | Should -Be 'Test Pack'
    }

    It 'writes a check report once and returns the exit code' {
        $strReport = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.json')
        (Test-DeviceInspectorPack -Path $script:strRoot -ReportPath $strReport).ExitCode | Should -Be 0
        (Get-Content -LiteralPath $strReport -Raw | ConvertFrom-Json).ActionCount | Should -Be 1
        { Test-DeviceInspectorPack -Path $script:strRoot -ReportPath $strReport } | Should -Throw
        $script:objPolicy = New-TestPolicy -Hash $script:strB
        (Test-DeviceInspectorPack -Path $script:strRoot).ExitCode | Should -Be 1
    }

    It 'checks without policy only without administrator rights' {
        $script:objPolicy = New-TestPolicy -Hash $script:strB
        Mock Test-DeviceInspectorElevated { $false }
        (Test-DeviceInspectorPack -Path $script:strRoot -PolicyAbsent).Passed | Should -BeTrue
        Mock Test-DeviceInspectorElevated { $true }
        (Test-DeviceInspectorPack -Path $script:strRoot -PolicyAbsent).ExitCode | Should -Be 2
    }
}

Describe 'Pack folder and settings' {
    It 'takes the argument, then the variable, then ProgramData' {
        $strOld = $env:DEVICEINSPECTOR_PACK_ROOT
        try {
            $env:DEVICEINSPECTOR_PACK_ROOT = ''
            (Get-DeviceInspectorPackRoot).IsDefault | Should -BeTrue
            $env:DEVICEINSPECTOR_PACK_ROOT = 'C:\x'
            (Get-DeviceInspectorPackRoot).Source | Should -Be 'Environment'
            (Get-DeviceInspectorPackRoot -PackRoot 'C:\y').Path | Should -Be 'C:\y'
        } finally {
            $env:DEVICEINSPECTOR_PACK_ROOT = $strOld
        }
    }

    It 'drops wrong settings and keeps the defaults' {
        $objSetting = ConvertTo-DeviceInspectorPackSetting -Setting ('{"siteServer":"CM01","siteCode":"long","batchLimit":5000,"scriptBatchSize":8,"collectionSuffixes":["-A"]}' | ConvertFrom-Json)
        $objSetting.SiteServer | Should -Be 'CM01'
        $objSetting.IsSiteReadOnly | Should -BeTrue
        $objSetting.SiteCode | Should -Be ''
        $objSetting.BatchLimit | Should -Be 50
        $objSetting.ScriptBatchSize | Should -Be 8
        $objSetting.CollectionSuffix | Should -Be '-A'
        @($objSetting.Problems).Count | Should -Be 2
    }
}

Describe 'Pack secrets' {
    BeforeAll {
        $script:strSecretPack = 'p23-test-' + [guid]::NewGuid().ToString('N')
    }
    AfterAll {
        $strKey = 'HKCU:\Software\DeviceInspector\Secrets\' + $script:strSecretPack
        if (Test-Path -LiteralPath $strKey) { Remove-Item -LiteralPath $strKey -Recurse -Confirm:$false }
    }

    It 'saves, lists, reads and deletes without a plain value in the registry' -Skip:$boolNetworkLogon {
        Set-DeviceInspectorPackSecret -PackName $script:strSecretPack -Key 'api' -Value (ConvertTo-SecureString -String 'Marker-42' -AsPlainText -Force)
        Get-DeviceInspectorPackSecretName -PackName $script:strSecretPack | Should -Be 'api'
        (Get-ItemProperty -LiteralPath ('HKCU:\Software\DeviceInspector\Secrets\' + $script:strSecretPack)).api | Should -Not -Match 'Marker'
        $objValue = Get-DeviceInspectorPackSecret -PackName $script:strSecretPack -Key 'api'
        (New-Object System.Management.Automation.PSCredential('s', $objValue)).GetNetworkCredential().Password | Should -Be 'Marker-42'
        Remove-DeviceInspectorPackSecret -PackName $script:strSecretPack -Key 'api' | Should -BeTrue
        Remove-DeviceInspectorPackSecret -PackName $script:strSecretPack -Key 'api' | Should -BeFalse
    }
}

}
