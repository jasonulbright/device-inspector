#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# Script run, script libraries, collections, repair, pack folders and limits. No test reaches
# a device or a site. Folders, links and access lists are temporary ones.

BeforeDiscovery {
    Import-Module -Name (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

InModuleScope -ModuleName DeviceInspectorCommon {

$boolElevated = Test-DeviceInspectorElevated

BeforeAll {
    function New-TestFolder { (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N')))).FullName }

    function Set-AdminOnlyAccess([string]$Path) {
        $objAcl = New-Object -TypeName 'System.Security.AccessControl.DirectorySecurity'
        $objAcl.SetSecurityDescriptorSddlForm('O:BAD:PAI(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;0x1200a9;;;BU)')
        Set-Acl -LiteralPath $Path -AclObject $objAcl
    }
}

Describe 'Script run and script files' {
    It 'runs each device once, whatever the case of the name' {
        $objScript = New-DeviceInspectorEditorScript -Name 'e' -Text "'x'"
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01', 'ws01' -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned) -DryRun
        @($objRun.Results).Count | Should -Be 1
    }

    It 'refuses a file without byte order mark that is not UTF-8' {
        $strFolder = New-TestFolder
        $strFile = Join-Path -Path $strFolder -ChildPath 'ansi.ps1'
        [System.IO.File]::WriteAllBytes($strFile, [byte[]](0x27, 0xE9, 0x27))
        { Read-DeviceInspectorScriptFile -Path $strFile } | Should -Throw -ExpectedMessage '*UTF-8*'
        @(Get-DeviceInspectorScriptLibrary -Tier User -ScriptPath $strFolder -WarningAction SilentlyContinue).Count | Should -Be 0
    }

    It 'refuses an unsigned organization script that others can change' {
        $script:strOrg = Join-Path -Path (New-TestFolder) -ChildPath 'Scripts'
        $null = New-Item -ItemType Directory -Path $script:strOrg
        Set-Content -LiteralPath (Join-Path -Path $script:strOrg -ChildPath 'o.ps1') -Value "'x'" -Encoding Ascii
        Mock Get-DeviceInspectorScriptFolder { $script:strOrg }
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Org
        $objCheck = Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)
        $objCheck.Allowed | Should -BeFalse
        $objCheck.Reason | Should -Match 'only administrators'
    }

    It 'runs an unsigned organization script from a folder of the administrators' -Skip:(-not $boolElevated) {
        $strParent = New-TestFolder
        Set-AdminOnlyAccess $strParent
        $script:strOrg = Join-Path -Path $strParent -ChildPath 'Scripts'
        $null = New-Item -ItemType Directory -Path $script:strOrg
        $strFile = Join-Path -Path $script:strOrg -ChildPath 'o.ps1'
        Set-Content -LiteralPath $strFile -Value "'x'" -Encoding Ascii
        foreach ($strItem in $script:strOrg, $strFile) {
            $objAcl = Get-Acl -LiteralPath $strItem
            $objAcl.SetOwner([System.Security.Principal.SecurityIdentifier]'S-1-5-32-544')
            Set-Acl -LiteralPath $strItem -AclObject $objAcl
        }
        Mock Get-DeviceInspectorScriptFolder { $script:strOrg }
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Org
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)).Reason | Should -Be ''
    }
}

Describe 'Device names with a domain' {
    BeforeAll {
        $script:ownedStubs = @()
        foreach ($strName in 'Get-CMDeviceCollection', 'Get-CMDevice', 'Get-CMDeviceCollectionDirectMembershipRule', 'Get-CMCollectionMember', 'Add-CMDeviceCollectionDirectMembershipRule', 'Remove-CMDeviceCollectionDirectMembershipRule') {
            if (-not (Get-Command -Name $strName -ErrorAction SilentlyContinue)) {
                Set-Item -Path "function:global:$strName" -Value { [CmdletBinding()] param ($Id, $Name, $CollectionId, $ResourceId, [switch]$Fast, [switch]$DisableWildcardHandling, [switch]$Force) }
                $script:ownedStubs += $strName
            }
        }
    }
    AfterAll {
        foreach ($strName in $script:ownedStubs) { Remove-Item -LiteralPath "function:$strName" -ErrorAction SilentlyContinue }
    }
    BeforeEach {
        Mock Test-DeviceInspectorConsole { [pscustomobject]@{ Available = $true; Message = '' } }
        Mock Connect-InspectorSite { [pscustomobject]@{ } }
        Mock Disconnect-InspectorSite { }
        Mock Get-CMDeviceCollection { [pscustomobject]@{ Name = 'Test'; LimitToCollectionID = 'SMS00001' } }
        Mock Get-CMDevice { [pscustomobject]@{ ResourceID = 100 } }
        Mock Get-CMDeviceCollectionDirectMembershipRule { }
        Mock Get-CMCollectionMember { [pscustomobject]@{ IsDirect = $true } }
        Mock Add-CMDeviceCollectionDirectMembershipRule { }
        Mock Invoke-SiteQuery { [pscustomobject]@{ ResourceID = 100; FullDomainName = 'A.CONTOSO.COM'; ResourceDomainORWorkgroup = 'A'; ResourceNames = @('WS01.a.contoso.com') } }
        $script:hashtableSite = @{ SiteServer = 'sms01'; SiteCode = 'XYZ' }
    }

    It 'does not mark the record of another domain' {
        $objResult = Set-DeviceInspectorReimageMark @script:hashtableSite -ComputerName 'WS01.b.contoso.com' -ReimageCollectionId 'XYZ00009'
        $objResult.Record.Succeeded | Should -BeFalse
        $objResult.Result[0].Status | Should -Be 'Other domain'
        Should -Invoke Add-CMDeviceCollectionDirectMembershipRule -Times 0 -Exactly
    }

    It 'accepts the domain of the record: <_>' -ForEach @('WS01.a.contoso.com', 'ws01.A.contoso.com.', 'WS01.a', 'WS01') {
        $objResult = Set-DeviceInspectorReimageMark @script:hashtableSite -ComputerName $_ -ReimageCollectionId 'XYZ00009' -DryRun
        $objResult.Result[0].Status | Should -Be 'Would change'
    }

    It 'changes nothing for another resource ID' {
        $objResult = Set-DeviceInspectorReimageMark @script:hashtableSite -ComputerName 'WS01' -ReimageCollectionId 'XYZ00009' -ExpectedResourceId 101
        $objResult.Record.Succeeded | Should -BeFalse
        Should -Invoke Add-CMDeviceCollectionDirectMembershipRule -Times 0 -Exactly
    }

    It 'keeps two domains in the host list and drops the short form' {
        $objList = ConvertTo-DeviceInspectorHostList -Text 'WS01.a.contoso.com WS01.b.contoso.com ws01 WS01.A.contoso.com'
        $objList.Name | Should -Be @('WS01.a.contoso.com', 'WS01.b.contoso.com')
        $objList.Duplicate | Should -Be 2
    }
}

Describe 'WMI backup' {
    It 'repairs nothing when the backup fails' {
        $strFolder = New-TestFolder
        $strTool = Join-Path -Path $strFolder -ChildPath 'winmgmt.cmd'
        Set-Content -LiteralPath $strTool -Value '@echo off', 'echo %1>>"%~dp0calls.txt"', 'exit /b 5' -Encoding Ascii
        $strBad = "[pscustomobject]@{ State = 'Inconsistent'; ExitCode = 1358; Text = 'inconsistent' }"
        $objResult = & $script:scriptBlockP20Repair $false 'ResetWmiRepository' "''" $strBad $strTool
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'backup'
        @(Get-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath 'calls.txt')) | Should -Be @('/backup')
    }
}

Describe 'Client install template' {
    It 'downloads into a new folder' {
        $strText = Get-DeviceInspectorClientInstallScript -ManagementPoint 'mp01.contoso.com' -SiteCode 'XYZ'
        $strText | Should -Match 'NewGuid'
        $strText | Should -Not -Match 'Temp\\ccmsetup\.exe'
        $arrError = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($strText, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
    }
}

Describe 'Pack folder below a folder that a user controls' {
    BeforeEach {
        Mock Test-DeviceInspectorElevated { $true }
        Mock Set-Acl { }
        $script:strBase = New-TestFolder
        $script:strVictim = New-TestFolder
        $script:strLink = Join-Path -Path $script:strBase -ChildPath 'DeviceInspector'
        $null = New-Item -ItemType Junction -Path $script:strLink -Value $script:strVictim
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:strLink) { [System.IO.Directory]::Delete($script:strLink) }
    }

    It 'creates and changes nothing through a junction' {
        { Initialize-DeviceInspectorPackRoot -Path $script:strLink } | Should -Throw -ExpectedMessage '*link*'
        { Initialize-DeviceInspectorPackRoot -Path (Join-Path -Path $script:strLink -ChildPath 'Packs') } | Should -Throw -ExpectedMessage '*link*'
        Should -Invoke Set-Acl -Times 0 -Exactly
        @(Get-ChildItem -LiteralPath $script:strVictim -Force).Count | Should -Be 0
    }

    It 'takes over no folder of an untrusted owner' {
        Mock Get-DeviceInspectorFolderOwner { 'S-1-5-21-1-2-3-1001' }
        { Initialize-DeviceInspectorPackRoot -Path $script:strVictim } | Should -Throw -ExpectedMessage '*owner*'
        Should -Invoke Set-Acl -Times 0 -Exactly
    }

    It 'installs no pack into a linked root' {
        Mock Read-DeviceInspectorPackContent { [pscustomobject]@{ Trusted = $true; Reason = ''; Files = @{ }; InventoryBytes = [byte[]]@() } }
        Mock ConvertFrom-DeviceInspectorPackManifest { [pscustomobject]@{ Name = 'P' } }
        { Install-DeviceInspectorPack -Source 'C:\none' -PackRoot $script:strLink } | Should -Throw -ExpectedMessage '*not installed*'
        @(Get-ChildItem -LiteralPath $script:strVictim -Force).Count | Should -Be 0
    }
}

Describe 'Limits' {
    It 'keeps the built-in actions when the drive of the pack folder is missing' {
        $strLetter = @('Q', 'R', 'W', 'Y' | Where-Object { -not (Get-PSDrive -Name $_ -ErrorAction SilentlyContinue) })[0]
        $objCatalog = Get-DeviceInspectorActionCatalog -PackRoot ('{0}:\Packs' -f $strLetter)
        @($objCatalog.Actions | Where-Object Source -EQ 'Built-in').Count | Should -Be 13
        @($objCatalog.Problems).Count | Should -Be 1
    }

    It 'ends at the time limit when a started process holds the output open' {
        $strText = 'Start-Process -FilePath ping.exe -ArgumentList ''-n 120 127.0.0.77'' -NoNewWindow; ''done'''
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $objResult = Invoke-DeviceInspectorPackProcess -Text $strText -TimeoutSeconds 10
        $objWatch.Elapsed.TotalSeconds | Should -BeLessThan 60
        $objResult.Succeeded | Should -BeFalse
        Start-Sleep -Seconds 2
        @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'PING.EXE'" | Where-Object { $_.CommandLine -like '*127.0.0.77*' }).Count | Should -Be 0
    }

    It 'stops a compressed policy that grows over the limit' {
        Mock Invoke-PolicyBodyRequest {
            $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
            $objDeflate = New-Object -TypeName 'System.IO.Compression.DeflateStream' -ArgumentList $objMemory, ([System.IO.Compression.CompressionMode]::Compress), $true
            $arrBlock = New-Object -TypeName 'byte[]' -ArgumentList 1048576
            foreach ($intBlock in 1..11) { $objDeflate.Write($arrBlock, 0, $arrBlock.Length) }
            $objDeflate.Close()
            $strHex = '789C' + ([System.BitConverter]::ToString($objMemory.ToArray()) -replace '-', '')
            , [System.Text.Encoding]::UTF8.GetBytes(('<PolicyXML Compression="zlib">{0}</PolicyXML>' -f $strHex))
        }
        $objResult = Get-DeviceInspectorPolicyBody -DownloadSource 'http://<mp>/SMS_MP/.sms_pol?a' -ManagementPoint 'mp01.example.test'
        $objResult.Succeeded | Should -BeFalse
        @($objResult.Detail) -join ' ' | Should -Match 'limit'
    }
}

}
