#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between blocks.')]
param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'P20P21.TestHelpers.ps1')
    $script:strRead = "[pscustomobject]@{ ManagementPoint = 'mp01.contoso.com'; SiteCode = 'XYZ'; ClientVersion = '5.00'; ClientService = `$true; CacheSizeMB = 5120; UsePkiCert = `$false; NoCrlCheck = `$false; Property = [ordered]@{ SMSSITECODE = 'XYZ'; FSP = 'fsp.contoso.com' } }"
    $script:strArgument = & (Get-Module -Name DeviceInspectorCommon) { $script:scriptBlockP27SetupArgument.ToString() }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force
}

Describe 'P20 setup settings' {
    It 'keeps the named settings and never a token' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty {
            [pscustomobject]@{
                InitialCommandLine          = '"C:\ccmsetup.exe" /regtoken:SECRETTOKEN SMSSITECODE=AAA DNSSUFFIX=contoso.com /UsePKICert /NoCRLCheck PASSWORD=SECRETWORD'
                LastSuccessfulInstallParams = '"/mp:MP01" "SMSSITECODE="XYZ"" FSP="fsp.contoso.com" CCMHTTPPORT="80"'
                LastValidMP                 = 'http://mp01.contoso.com/'
            }
        }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { throw 'no client' }
        Mock -ModuleName DeviceInspectorCommon Get-Service { }
        Mock -ModuleName DeviceInspectorCommon Get-Process { }
        $objRead = Invoke-TestBlock -BlockName 'scriptBlockP20SetupRead' -ArgumentList @()
        $objRead.ManagementPoint | Should -Be 'mp01.contoso.com'
        $objRead.SiteCode | Should -Be 'XYZ'
        $objRead.UsePkiCert | Should -BeTrue
        $objRead.NoCrlCheck | Should -BeTrue
        $objRead.Property['DNSSUFFIX'] | Should -Be 'contoso.com'
        $objRead.Property['CCMHTTPPORT'] | Should -Be '80'
        (ConvertTo-Json -InputObject $objRead) | Should -Not -Match 'SECRET'
    }
}

Describe 'P20 client setup' {
    BeforeEach {
        $script:intP20Line = 0
        Mock -ModuleName DeviceInspectorCommon Get-Process { }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ Id = 1 } }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
        Mock -ModuleName DeviceInspectorCommon Start-Service { }
        Mock -ModuleName DeviceInspectorCommon New-Item { }
        Mock -ModuleName DeviceInspectorCommon Remove-Item { }
        Mock -ModuleName DeviceInspectorCommon Invoke-WebRequest { }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation' } } }
        Mock -ModuleName DeviceInspectorCommon Get-Item { [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = 'ccmsetup.exe'; ProductName = 'Microsoft Configuration Manager'; FileVersion = '5.00.9146.1012' } } }
        Mock -ModuleName DeviceInspectorCommon Get-Service { [pscustomobject]@{ Status = 'Running' } }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ ClientVersion = '5.00' } }
    }
    It 'runs nothing in a dry run and shows the command' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($true, 'Install', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)
        ($objResult.Steps -join ' ') | Should -Match '/mp:mp01.contoso.com /forceinstall SMSSITECODE=XYZ FSP=fsp.contoso.com SMSCACHESIZE=5120'
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-WebRequest -Times 0 -Exactly
    }
    It 'keeps /UsePKICert and /NoCRLCheck on a reinstall' {
        $strRead = $script:strRead.Replace('UsePkiCert = $false; NoCrlCheck = $false', 'UsePkiCert = $true; NoCrlCheck = $true')
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($true, 'Install', '', '', $false, 5, "''", $strRead, $null, $script:strArgument)
        ($objResult.Steps -join ' ') | Should -Match '/mp:mp01.contoso.com /UsePKICert /NoCRLCheck /forceinstall'
    }
    It 'refuses when the device is busy' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($false, 'Install', '', '', $false, 5, "'a task sequence runs'", $script:strRead, $null, $script:strArgument)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
    It 'reads the return code of this run: <Code>' -ForEach @(
        @{ Code = '0'; Ok = $true }, @{ Code = '7'; Ok = $true }, @{ Code = '6'; Ok = $false }
    ) {
        $script:strP20Code = $Code
        Mock -ModuleName DeviceInspectorCommon Select-String {
            $script:intP20Line++
            if ($script:intP20Line -eq 1) { return }
            $strLine = 'CcmSetup is exiting with return code {0}' -f $script:strP20Code
            [pscustomobject]@{ Line = $strLine; Matches = @([regex]::Match($strLine, 'CcmSetup is exiting with return code (\d+)|CcmSetup failed with error code (0x[0-9A-Fa-f]+)')) }
        }
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($false, 'Install', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)
        $objResult.Succeeded | Should -Be $Ok
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 1 -Exactly
    }
    It 'runs no file without a Microsoft signature' {
        Mock -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned'; SignerCertificate = $null } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($false, 'Install', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
    It 'does not uninstall in a dry run' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($true, 'Uninstall', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
}

Describe 'P20 install script' {
    It 'is a script without a syntax error' {
        $strText = Get-DeviceInspectorClientInstallScript -ManagementPoint 'mp01.contoso.com' -SiteCode 'XYZ'
        $arrToken = $null
        $arrError = $null
        $null = [System.Management.Automation.Language.Parser]::ParseInput($strText, [ref]$arrToken, [ref]$arrError)
        @($arrError).Count | Should -Be 0
    }
    It 'runs nothing in a dry run and never logs the text' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20SetupScript' -ArgumentList @($true, "throw 'SECRETTOKEN'", "''")
        $objResult.Succeeded | Should -BeTrue
        (ConvertTo-Json -InputObject $objResult) | Should -Not -Match 'SECRET'
    }
    It 'never logs the error text' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20SetupScript' -ArgumentList @($false, "throw 'SECRETTOKEN'", "''")
        $objResult.Succeeded | Should -BeFalse
        (ConvertTo-Json -InputObject $objResult) | Should -Not -Match 'SECRETTOKEN'
    }
    It 'refuses a syntax error' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20SetupScript' -ArgumentList @($false, 'if (', "''")).Succeeded | Should -BeFalse
    }
}

Describe 'P20 setup public functions' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('a') } }
    }
    It 'passes the operation after the dry run' {
        $null = Invoke-DeviceInspectorClientInstall -ComputerName 'WS01' -DryRun
        $null = Invoke-DeviceInspectorClientUninstall -ComputerName 'WS01' -DryRun
        $null = Invoke-DeviceInspectorClientInstallScript -ComputerName 'WS01' -ScriptText 'Get-Date' -DryRun
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -ParameterFilter { $ArgumentList[1] -eq 'Install' }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -ParameterFilter { $ArgumentList[1] -eq 'Uninstall' }
    }
    It 'sends the reinstall values and puts the switches first' {
        $null = Invoke-DeviceInspectorClientInstall -ComputerName 'WS01' -UsePkiCert -Source '\\server01\client' -SetupArgument '/logon FSP=fsp02.contoso.com' -DryRun
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -ParameterFilter {
            $hash = @($ArgumentList | Where-Object { $_ -is [hashtable] })[0]
            $hash.UsePkiCert -and $hash.Source -eq '\\server01\client' -and $hash.Switch -contains '/logon' -and $hash.Property -contains 'FSP=fsp02.contoso.com'
        }
    }
    It 'refuses a secret before anything runs' {
        { Invoke-DeviceInspectorClientInstall -ComputerName 'WS01' -SetupArgument '/regtoken:abc' } | Should -Throw
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 0 -Exactly
    }
    It 'writes the chosen values into the install script' {
        $strText = Get-DeviceInspectorClientInstallScript -ManagementPoint 'mp01.contoso.com' -SiteCode 'XYZ' -UsePkiCert -SetupArgument 'FSP=fsp.contoso.com'
        $strText | Should -Match '/mp:mp01\.contoso\.com /UsePKICert /forceinstall SMSSITECODE=XYZ FSP=fsp\.contoso\.com'
    }
    It 'rejects a management point with other characters' {
        { Invoke-DeviceInspectorClientInstall -ComputerName 'WS01' -ManagementPoint 'a b' } | Should -Throw
    }
}
