#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# The client reinstall choices of Options: the text check, the command line and the settings.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule

    function New-TestDevice {
        [pscustomobject]@{
            ManagementPoint = 'mp01.contoso.com'; SiteCode = 'AB1'; ClientVersion = '5.00.9999.1000'; ClientService = $true
            CacheSizeMB = 5120; UsePkiCert = $false; NoCrlCheck = $false; Property = [ordered]@{ FSP = 'fsp01.contoso.com' }
        }
    }
}

Describe 'Test-DeviceInspectorClientSetupText' {
    It 'accepts an empty text' {
        (Test-DeviceInspectorClientSetupText -Text '').Valid | Should -BeTrue
    }

    It 'splits switches and properties and keeps quoted values' {
        $result = Test-DeviceInspectorClientSetupText -Text 'CCMHOSTNAME="a b" /skipprereq:silverlight.exe /logon'
        $result.Valid | Should -BeTrue
        $result.Switch | Should -Be @('/skipprereq:silverlight.exe', '/logon')
        $result.Property | Should -Be @('CCMHOSTNAME="a b"')
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'a registration token'; Text = '/regtoken:abc' }
        @{ Case = 'a password'; Text = 'SMSPASSWORD=abc' }
        @{ Case = 'an uninstall switch'; Text = '/uninstall' }
        @{ Case = 'a single quotation mark'; Text = 'FSP="abc' }
        @{ Case = 'a new line'; Text = "FSP=a`nFSP=b" }
        @{ Case = 'a plain word'; Text = 'hello' }
    ) {
        $result = Test-DeviceInspectorClientSetupText -Text $Text
        $result.Valid | Should -BeFalse
        $result.Message | Should -Not -BeNullOrEmpty
        @($result.Switch).Count | Should -Be 0
    }
}

Describe 'Get-DeviceInspectorClientInstallCommand' {
    It 'keeps what the device uses when nothing is chosen' {
        Get-DeviceInspectorClientInstallCommand -Device (New-TestDevice) |
            Should -Be 'ccmsetup.exe /mp:mp01.contoso.com /forceinstall SMSSITECODE=AB1 FSP=fsp01.contoso.com SMSCACHESIZE=5120'
    }

    It 'puts every switch before the properties' {
        $line = Get-DeviceInspectorClientInstallCommand -Device (New-TestDevice) -UsePkiCert -NoCrlCheck -Source '\\server01\client' `
            -ManagementPoint 'mp02.contoso.com' -SiteCode 'CD2' -SetupArgument 'CCMHTTPPORT=80 /logon FSP=fsp02.contoso.com'
        $line | Should -Be 'ccmsetup.exe /source:"\\server01\client" /mp:mp02.contoso.com /UsePKICert /NoCRLCheck /forceinstall /logon SMSSITECODE=CD2 SMSCACHESIZE=5120 CCMHTTPPORT=80 FSP=fsp02.contoso.com'
    }

    It 'lets a further switch replace the value of the same name' {
        $line = Get-DeviceInspectorClientInstallCommand -Device (New-TestDevice) -SetupArgument '/mp:other.contoso.com SMSSITECODE=EF3'
        $line | Should -Not -Match 'mp01'
        $line | Should -Not -Match 'SMSSITECODE=AB1'
        $line | Should -Match '/mp:other\.contoso\.com .*SMSSITECODE=EF3'
    }

    It 'adds nothing of the device without a device' {
        Get-DeviceInspectorClientInstallCommand -Device $null -UsePkiCert | Should -Be 'ccmsetup.exe /UsePKICert SMSSITECODE=AUTO'
    }

    It 'throws for a text with a secret' {
        { Get-DeviceInspectorClientInstallCommand -Device $null -SetupArgument '/regtoken:abc' } | Should -Throw
    }
}

Describe 'Client reinstall settings' {
    It 'starts empty and unchecked' {
        $default = Get-DeviceInspectorSettingDefault
        $default.ReinstallUsePkiCert | Should -BeFalse
        $default.ReinstallNoCrlCheck | Should -BeFalse
        foreach ($name in 'ReinstallManagementPoint', 'ReinstallSource', 'ReinstallSiteCode', 'ReinstallArgument') { $default[$name] | Should -Be '' }
        @((Get-DeviceInspectorClientReinstallParameter -Settings $default).Keys).Count | Should -Be 0
    }

    It 'gives only the values that are set' {
        $settings = Get-DeviceInspectorSettingDefault
        $settings.ReinstallUsePkiCert = $true
        $settings.ReinstallSiteCode = 'AB1'
        $choice = Get-DeviceInspectorClientReinstallParameter -Settings $settings
        @($choice.Keys | Sort-Object) | Should -Be @('SiteCode', 'UsePkiCert')
    }

    It 'refuses the value of <Name>' -ForEach @(
        @{ Name = 'ReinstallManagementPoint'; Value = 'a b' }
        @{ Name = 'ReinstallSource'; Value = 'C:\a"b' }
        @{ Name = 'ReinstallSiteCode'; Value = 'ABCD' }
        @{ Name = 'ReinstallArgument'; Value = 'SMSPASSWORD=x' }
    ) {
        $settings = Get-DeviceInspectorSettingDefault
        (Set-DeviceInspectorSetting -Settings $settings -Name $Name -Value $Value).Succeeded | Should -BeFalse
        $settings[$Name] | Should -Be ''
    }
}
