#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Fake passwords of test credentials.')]
param ()

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:objCredential = New-Object System.Management.Automation.PSCredential('CONTOSO\test', (ConvertTo-SecureString 'not-a-real-password' -AsPlainText -Force))
    function Get-TestSetting { $h = Get-DeviceInspectorSettingDefault; $h['SMSProvider'] = ''; $h['SiteCode'] = ''; $h }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Command line' {
    It 'reads the device and has no account argument' {
        $obj = ConvertTo-DeviceInspectorStartOption -Argument 'WS01'
        $obj.ComputerName | Should -Be 'WS01'
        @($obj.Problems).Count | Should -Be 0
        @($obj.PSObject.Properties.Name | Where-Object { $_ -match 'User|Password' }).Count | Should -Be 0
        Get-DeviceInspectorUsageText | Should -Not -Match 'Username|Password'
    }
    It 'gives no device when an argument is wrong: <Argument>' -ForEach @(
        @{ Argument = @('/Password', 'Secret1') }
        @{ Argument = @('-Password', 'Secret1') }
        @{ Argument = @('/Password:Secret1', 'WS01') }
        @{ Argument = @('/Username:CONTOSO\a', 'WS01') }
        @{ Argument = @('WS01', 'Secret1') }
    ) {
        $obj = ConvertTo-DeviceInspectorStartOption -Argument $Argument
        $obj.ComputerName | Should -Be ''
        @($obj.Problems).Count | Should -BeGreaterThan 0
        ($obj | ConvertTo-Json) | Should -Not -Match 'Secret1|CONTOSO'
    }
    It 'reads -ComputerName, -debug, --no-elevate and the switches' {
        (ConvertTo-DeviceInspectorStartOption -Argument '-ComputerName', 'WS02', '--no-elevate').ComputerName | Should -Be 'WS02'
        (ConvertTo-DeviceInspectorStartOption -Argument '-debug').ComputerName | Should -Be '127.0.0.1'
        (ConvertTo-DeviceInspectorStartOption -Argument '/?').ShowUsage | Should -BeTrue
        (ConvertTo-DeviceInspectorStartOption -Argument '/RegisterConsole').RegisterConsole | Should -BeTrue
        (ConvertTo-DeviceInspectorStartOption -Argument '/UnRegisterConsole').UnregisterConsole | Should -BeTrue
        (ConvertTo-DeviceInspectorStartOption).ComputerName | Should -Be ''
    }
    It 'never repeats the text of a wrong argument' {
        $obj = ConvertTo-DeviceInspectorStartOption -Argument 'WS01', 'SecretText1'
        @($obj.Problems).Count | Should -Be 1
        $obj.Problems[0] | Should -Not -Match 'SecretText1'
    }
    It 'refuses a wrong device name and both console switches' {
        (ConvertTo-DeviceInspectorStartOption -Argument 'a;b').ComputerName | Should -Be ''
        $obj = ConvertTo-DeviceInspectorStartOption -Argument '/RegisterConsole', '/UnRegisterConsole'
        $obj.RegisterConsole | Should -BeFalse
        $obj.UnregisterConsole | Should -BeFalse
        @($obj.Problems).Count | Should -Be 1
    }
    It 'tells in its help that Alternate Credentials can change the account' {
        $strHelp = (Get-Help -Name 'ConvertTo-DeviceInspectorStartOption' -Full).description | Out-String
        $strHelp | Should -Match 'Alternate Credentials'
        $strHelp | Should -Not -Match 'permissions\s+of the signed-in user'
    }
    It 'names every switch in the usage text' {
        $str = Get-DeviceInspectorUsageText
        foreach ($s in '/RegisterConsole', '/UnRegisterConsole', '-debug', '/?') { $str.Contains($s) | Should -BeTrue -Because $s }
    }
}

Describe 'Connection texts' {
    It 'adds the domain only to a bare user name' {
        Resolve-DeviceInspectorUserName -UserName 'admin' -Domain 'CONTOSO' | Should -Be 'CONTOSO\admin'
        Resolve-DeviceInspectorUserName -UserName 'a@contoso.com' -Domain 'CONTOSO' | Should -Be 'a@contoso.com'
        Resolve-DeviceInspectorUserName -UserName '.\admin' -Domain 'CONTOSO' | Should -Be '.\admin'
        Resolve-DeviceInspectorUserName -UserName '' -Domain 'CONTOSO' | Should -Be ''
    }
    It 'warns for an IP address with no credential and for this computer with no rights' {
        @(Get-DeviceInspectorConnectionWarning -ComputerName '192.0.2.10' -IsElevated $true).Count | Should -Be 1
        @(Get-DeviceInspectorConnectionWarning -ComputerName '192.0.2.10' -HasCredential -IsElevated $true).Count | Should -Be 0
        @(Get-DeviceInspectorConnectionWarning -ComputerName 'localhost' -IsElevated $false).Count | Should -Be 1
        @(Get-DeviceInspectorConnectionWarning -ComputerName 'localhost' -IsElevated $true).Count | Should -Be 0
        @(Get-DeviceInspectorConnectionWarning -ComputerName 'WS01' -IsElevated $false).Count | Should -Be 0
    }
    It 'puts the device in the window title' {
        Get-DeviceInspectorWindowTitle -ComputerName 'ws01' | Should -Be 'Device Inspector - WS01'
        Get-DeviceInspectorWindowTitle | Should -Be 'Device Inspector'
    }
    It 'pings this computer and reports a name that does not exist' {
        $obj = Test-DeviceInspectorPing -ComputerName '127.0.0.1'
        $obj.Replied | Should -BeTrue
        $obj.Address | Should -Be '127.0.0.1'
        $obj = Test-DeviceInspectorPing -ComputerName 'no-such-host.invalid' -TimeoutMilliseconds 1000
        $obj.Replied | Should -BeFalse
        $obj.Text | Should -Match 'No reply'
    }
}

Describe 'Settings' {
    It 'survive a save and a read of the preferences file' {
        $strPath = Join-Path $TestDrive 'prefs.json'
        $hashtable = Get-TestSetting
        (Set-DeviceInspectorSetting -Settings $hashtable -Name WinRmPort -Value '5986').Succeeded | Should -BeTrue
        Add-DeviceInspectorRecentDevice -Settings $hashtable -ComputerName 'WS01' | Out-Null
        Set-DeviceInspectorPinnedPage -Settings $hashtable -Name 'Services' | Out-Null
        Save-SuiteSettings -Path $strPath -Settings $hashtable | Should -BeTrue
        $objRead = Read-SuiteSettings -Path $strPath -Defaults (Get-DeviceInspectorSettingDefault)
        $objRead['WinRmPort'] | Should -Be 5986
        @($objRead['RecentDevices']) | Should -Be @('WS01')
        @($objRead['PinnedPages']) | Should -Contain 'Services'
    }
    It 'gives the update check an on switch, a 24 hour interval and no last check' {
        $hashtable = Get-TestSetting
        $hashtable['UpdateCheckEnabled'] | Should -BeTrue
        $hashtable['UpdateCheckIntervalHours'] | Should -Be 24
        $hashtable['UpdateLastCheckUtc'] | Should -Be ''
        (Set-DeviceInspectorSetting -Settings $hashtable -Name UpdateCheckIntervalHours -Value '720').Succeeded | Should -BeTrue
        (Set-DeviceInspectorSetting -Settings $hashtable -Name UpdateLastCheckUtc -Value '2026-12-22T08:30:00Z').Succeeded | Should -BeTrue
        (Set-DeviceInspectorSetting -Settings $hashtable -Name UpdateCheckEnabled -Value $false).Succeeded | Should -BeTrue
        $hashtable['UpdateCheckIntervalHours'] | Should -Be 720
    }
    It 'keeps no password setting' {
        @((Get-DeviceInspectorSettingDefault).Keys | Where-Object { $_ -match 'Password|Secret' }).Count | Should -Be 0
    }
    It 'refuses <Name> = <Value>' -ForEach @(
        @{ Name = 'WinRmPort'; Value = 70000 }
        @{ Name = 'WinRmPort'; Value = 'abc' }
        @{ Name = 'WinRmUseSsl'; Value = 'yes' }
        @{ Name = 'Theme'; Value = 'Pink' }
        @{ Name = 'ScriptSignerThumbprint'; Value = '1234' }
        @{ Name = 'ClientInstallSiteCode'; Value = 'ABCD' }
        @{ Name = 'UpdateCheckIntervalHours'; Value = 0 }
        @{ Name = 'UpdateCheckIntervalHours'; Value = 721 }
        @{ Name = 'UpdateCheckIntervalHours'; Value = 'daily' }
        @{ Name = 'UpdateCheckEnabled'; Value = 'yes' }
        @{ Name = 'UpdateLastCheckUtc'; Value = 'yesterday' }
        @{ Name = 'NoSuchSetting'; Value = 1 }
    ) {
        $hashtable = Get-TestSetting
        $before = $hashtable[$Name]
        (Set-DeviceInspectorSetting -Settings $hashtable -Name $Name -Value $Value).Succeeded | Should -BeFalse
        $hashtable[$Name] | Should -Be $before
    }
    It 'stores a thumbprint from the certificate window in upper case without spaces' {
        $hashtable = Get-TestSetting
        $strTyped = [string][char]0x200E + ('ab ' * 20).Trim()
        (Set-DeviceInspectorSetting -Settings $hashtable -Name ScriptSignerThumbprint -Value $strTyped).Succeeded | Should -BeTrue
        $hashtable['ScriptSignerThumbprint'] | Should -BeExactly ('AB' * 20)
    }
    It 'keeps the last ten devices, newest first, without doubles' {
        $hashtable = Get-TestSetting
        1..12 | ForEach-Object { Add-DeviceInspectorRecentDevice -Settings $hashtable -ComputerName "WS$_" | Out-Null }
        Add-DeviceInspectorRecentDevice -Settings $hashtable -ComputerName 'ws5' | Out-Null
        @($hashtable['RecentDevices']).Count | Should -Be 10
        $hashtable['RecentDevices'][0] | Should -Be 'ws5'
        @($hashtable['RecentDevices'] | Where-Object { $_ -eq 'WS5' }).Count | Should -Be 1
    }
    It 'pins once and unpins' {
        $hashtable = Get-TestSetting
        Set-DeviceInspectorPinnedPage -Settings $hashtable -Name 'Logs' | Out-Null
        @($hashtable['PinnedPages'] | Where-Object { $_ -eq 'Logs' }).Count | Should -Be 1
        Set-DeviceInspectorPinnedPage -Settings $hashtable -Name 'Logs' -Unpin | Out-Null
        $hashtable['PinnedPages'] | Should -Not -Contain 'Logs'
        foreach ($strName in @($hashtable['PinnedPages'])) { Set-DeviceInspectorPinnedPage -Settings $hashtable -Name $strName -Unpin | Out-Null }
        @($hashtable['PinnedPages']).Count | Should -Be 0
    }
    It 'reports a preferences file that cannot be read' {
        $strPath = Join-Path $TestDrive 'bad.json'
        Get-DeviceInspectorSettingFileProblem -Path $strPath | Should -BeNullOrEmpty
        Set-Content -LiteralPath $strPath -Value '{ not json'
        Get-DeviceInspectorSettingFileProblem -Path $strPath | Should -Match 'default settings'
        Set-Content -LiteralPath $strPath -Value '{}'
        Get-DeviceInspectorSettingFileProblem -Path $strPath | Should -BeNullOrEmpty
    }
}

Describe 'Page search' {
    BeforeAll {
        $script:arrPage = @(
            [pscustomobject]@{ Name = 'Services'; Title = 'Services'; Description = '' }
            [pscustomobject]@{ Name = 'Client Actions'; Title = 'Client Actions'; Description = '' }
        )
    }
    It 'finds by every word of the title' {
        @(Select-DeviceInspectorPage -Page $script:arrPage -Text 'act cli').Name | Should -Be 'Client Actions'
        @(Select-DeviceInspectorPage -Page $script:arrPage -Text '  ').Count | Should -Be 0
        @(Select-DeviceInspectorPage -Page $script:arrPage -Text 'xyz').Count | Should -Be 0
    }
    It 'returns the pinned pages in pin order and leaves out an unknown name' {
        @(Select-DeviceInspectorPage -Page $script:arrPage -Pinned 'Client Actions', 'Gone', 'Services').Name | Should -Be @('Client Actions', 'Services')
        @(Select-DeviceInspectorPage -Page $script:arrPage -Pinned @()).Count | Should -Be 0
    }
}

Describe 'Theme and script trust' {
    It 'resolves the theme' {
        Resolve-DeviceInspectorTheme -DarkMode $false | Should -Be 'Light'
        Resolve-DeviceInspectorTheme | Should -Be 'Dark'
        Resolve-DeviceInspectorTheme -Theme HighContrast | Should -Be 'HighContrast'
        Resolve-DeviceInspectorTheme -Theme System -PersonalizePath 'HKCU:\Software\NoSuchKeyOfTheTest' | Should -Be 'Light'
    }
    It 'needs a signed script by default' {
        $obj = Get-DeviceInspectorScriptTrust -Settings (Get-TestSetting)
        $obj.Policy.AllowUnsigned | Should -BeFalse
        $obj.Policy.TrustAnySigner | Should -BeFalse
        @($obj.Policy.SignerThumbprint).Count | Should -Be 0
        $obj.Message | Should -Match 'No signer'
    }
    It 'does not count a text value as on and drops a wrong thumbprint' {
        $hashtable = Get-TestSetting
        $hashtable['AllowUnsignedScripts'] = 'false'
        $hashtable['ScriptSignerThumbprint'] = 'xyz'
        $obj = Get-DeviceInspectorScriptTrust -Settings $hashtable
        $obj.Policy.AllowUnsigned | Should -BeFalse
        @($obj.Policy.SignerThumbprint).Count | Should -Be 0
        $obj.Problem | Should -Not -BeNullOrEmpty
    }
    It 'lists only code signing certificates and each one once' {
        { Get-DeviceInspectorSignerCertificate -StorePath 'Cert:\CurrentUser\NoSuchStore' } | Should -Not -Throw
        $arr = @(Get-DeviceInspectorSignerCertificate -StorePath 'Cert:\LocalMachine\TrustedPublisher', 'Cert:\LocalMachine\TrustedPublisher', 'Cert:\LocalMachine\Root')
        @($arr | Group-Object Thumbprint | Where-Object { $_.Count -gt 1 }).Count | Should -Be 0
    }
}

Describe 'Site and first run' {
    It 'takes the launcher site, then the pack, then the saved values' {
        $hashtable = Get-TestSetting
        (Resolve-DeviceInspectorSiteSetting -Settings $hashtable).Source | Should -Be 'None'
        $hashtable['SMSProvider'] = 'sms01'; $hashtable['SiteCode'] = 'AB1'
        (Resolve-DeviceInspectorSiteSetting -Settings $hashtable).Source | Should -Be 'Saved'
        $objPack = [pscustomobject]@{ IsSiteReadOnly = $true; SiteServer = 'sms02'; SiteCode = 'CD2' }
        $obj = Resolve-DeviceInspectorSiteSetting -Settings $hashtable -PackSetting $objPack
        $obj.SiteServer | Should -Be 'sms02'
        $obj.IsReadOnly | Should -BeTrue
        $obj = Resolve-DeviceInspectorSiteSetting -Settings $hashtable -PackSetting $objPack -Site ([pscustomobject]@{ Active = $true; SiteCode = 'EF3' })
        $obj.Source | Should -Be 'Launcher'
        $obj.SiteCode | Should -Be 'EF3'
    }
    It 'saves a valid site, refuses a half site and clears' {
        $hashtable = Get-TestSetting
        (Set-DeviceInspectorSiteSetting -Settings $hashtable -SiteServer 'sms01.example.com').Succeeded | Should -BeFalse
        (Set-DeviceInspectorSiteSetting -Settings $hashtable).Succeeded | Should -BeFalse
        (Set-DeviceInspectorSiteSetting -Settings $hashtable -SiteServer 'sms01.example.com' -SiteCode 'xy1').Succeeded | Should -BeTrue
        $hashtable['SiteCode'] | Should -BeExactly 'XY1'
        Set-DeviceInspectorSiteSetting -Settings $hashtable -Clear | Out-Null
        $hashtable['SMSProvider'] | Should -Be ''
    }
    It 'shows the setup once, and not to a user who has a site' {
        $hashtable = Get-TestSetting
        (Get-DeviceInspectorFirstRunState -Settings $hashtable).Required | Should -BeTrue
        (Complete-DeviceInspectorFirstRun -Settings $hashtable -SiteServer 'sms01' -SiteCode 'toolong').Succeeded | Should -BeFalse
        $hashtable['SetupComplete'] | Should -BeFalse
        (Complete-DeviceInspectorFirstRun -Settings $hashtable -Skip -SiteServer 'sms01').Succeeded | Should -BeTrue
        $hashtable['SMSProvider'] | Should -Be ''
        (Get-DeviceInspectorFirstRunState -Settings $hashtable).Required | Should -BeFalse
        $hashtable = Get-TestSetting
        $hashtable['SMSProvider'] = 'sms01'
        (Get-DeviceInspectorFirstRunState -Settings $hashtable).Required | Should -BeFalse
    }
}

Describe 'Log retention' {
    It 'removes only old dated logs' {
        $strFolder = Join-Path $TestDrive 'logs'
        $null = New-Item -ItemType Directory -Path $strFolder
        $arrOld = 'DeviceInspector-20260101-010101.log', 'DeviceInspector-startup-20260101-010101.txt', 'DeviceInspector-crash-20260101-010101.txt'
        foreach ($strName in $arrOld + @('DeviceInspector-actions.log', 'other.log', 'DeviceInspector-20261231-010101.log')) {
            $objFile = New-Item -ItemType File -Path (Join-Path $strFolder $strName)
            if ($strName -ne 'DeviceInspector-20261231-010101.log') { $objFile.LastWriteTime = (Get-Date).AddDays(-20) }
        }
        @(Remove-DeviceInspectorOldLog -Path $strFolder -DryRun).Count | Should -Be 3
        @(Get-ChildItem $strFolder).Count | Should -Be 6
        @(Remove-DeviceInspectorOldLog -Path $strFolder | Sort-Object) | Should -Be @($arrOld | Sort-Object)
        @(Get-ChildItem $strFolder).Name | Sort-Object | Should -Be @('DeviceInspector-20261231-010101.log', 'DeviceInspector-actions.log', 'other.log')
    }
}

Describe 'Connection option' {
    AfterAll { Set-DeviceInspectorConnectionOption | Out-Null }
    It 'sets and resets the defaults of the module only' {
        Set-DeviceInspectorConnectionOption -Port 5999 -UseSsl | Out-Null
        InModuleScope DeviceInspectorCommon {
            $PSDefaultParameterValues['Invoke-Command:Port'] | Should -Be 5999
            $PSDefaultParameterValues['Test-WSMan:UseSSL'] | Should -BeTrue
        }
        $global:PSDefaultParameterValues['Invoke-Command:Port'] | Should -BeNullOrEmpty
        Set-DeviceInspectorConnectionOption | Out-Null
        InModuleScope DeviceInspectorCommon { $PSDefaultParameterValues.Count | Should -Be 0 }
    }
    It 'has no local Invoke-Command in the module, because the defaults would break it' {
        $arrBare = foreach ($objFile in Get-ChildItem -LiteralPath (Join-Path $script:AppRoot 'Module') -Filter '*.ps*1') {
            $objAst = [System.Management.Automation.Language.Parser]::ParseFile($objFile.FullName, [ref]$null, [ref]$null)
            foreach ($objCall in $objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-Command' }, $true)) {
                if ($objFile.Name -eq 'DeviceInspector.P29.Credential.ps1') { continue }
                if (@(Get-CommandParameterName -Command $objCall) -notcontains 'ComputerName') { '{0}:{1}' -f $objFile.Name, $objCall.Extent.StartLineNumber }
            }
        }
        @($arrBare) | Should -BeNullOrEmpty
    }
    It 'sends a module call to the port' {
        # Nothing listens on the port, so the call of the module fails; without the default it would use 5985.
        Set-DeviceInspectorConnectionOption -Port 1 | Out-Null
        InModuleScope DeviceInspectorCommon {
            { Invoke-ActionDeviceScript -ComputerName $env:COMPUTERNAME -ScriptBlock { 1 } } | Should -Throw
        }
    }
}

Describe 'WinRM options outside Invoke-Command' {
    AfterAll { Set-DeviceInspectorConnectionOption | Out-Null }
    It 'gives the CIM session of the event watch the port and SSL' {
        Set-DeviceInspectorConnectionOption -Port 5999 -UseSsl | Out-Null
        InModuleScope DeviceInspectorCommon {
            Mock New-CimSession { 'session' }
            Mock New-CimSessionOption { New-Object Microsoft.Management.Infrastructure.Options.WSManSessionOptions }
            New-EventWatchSession -ComputerName 'WS01' | Out-Null
            Should -Invoke New-CimSessionOption -Times 1 -ParameterFilter { $UseSsl }
            Should -Invoke New-CimSession -Times 1 -ParameterFilter { $Port -eq 5999 -and $null -ne $SessionOption }
        }
    }
    It 'gives the CIM session no option after a reset' {
        Set-DeviceInspectorConnectionOption | Out-Null
        InModuleScope DeviceInspectorCommon {
            Mock New-CimSession { 'session' }
            New-EventWatchSession -ComputerName 'WS01' | Out-Null
            Should -Invoke New-CimSession -Times 1 -ParameterFilter { -not $Port -and $null -eq $SessionOption }
        }
    }
    It 'checks a turned-on WinRM on the default ports, not on the chosen port' {
        Set-DeviceInspectorConnectionOption -Port 5999 -UseSsl | Out-Null
        InModuleScope DeviceInspectorCommon {
            $script:listPort = New-Object System.Collections.Generic.List[string]
            Mock Test-WSMan { $script:listPort.Add(('{0} {1}' -f $Port, [bool]$UseSSL)); throw 'no answer' }
            (Test-DeviceInspectorWinRm -ComputerName 'WS01').Answers | Should -BeFalse
            $script:listPort | Should -Be @('5985 False', '5986 True')
        }
    }
}

Describe 'Probe and dossier' {
    It 'calls only read commands on the device' {
        $strFile = Join-Path $script:AppRoot 'Module\DeviceInspector.P27.Connection.ps1'
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($strFile, [ref]$null, [ref]$null)
        $objNode = $objAst.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:scriptBlockConnectionProbe' }, $true)
        $arrName = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ } | Sort-Object -Unique)
        foreach ($strName in $arrName) { @('Get-CimInstance', 'Get-Item', 'Get-ItemProperty', 'Test-Path', 'New-Object', 'Invoke-CimMethod') | Should -Contain $strName }
        @($objNode.Extent.Text | Select-String -Pattern "-MethodName '(\w+)'" -AllMatches).Matches.ForEach({ $_.Groups[1].Value }) | Should -Be 'DetermineIfRebootPending'
    }
    It 'reads this computer' {
        InModuleScope DeviceInspectorCommon {
            $obj = & $script:scriptBlockConnectionProbe
            $obj.OperatingSystem.Caption | Should -Match 'Windows'
            $obj.UptimeText | Should -Match 'days'
            $obj.PendingRestart.ComponentServicing | Should -BeOfType ([bool])
        }
    }
    It 'returns the failure of a connection as a result' {
        InModuleScope DeviceInspectorCommon -Parameters @{ objCredential = $script:objCredential } {
            param([System.Management.Automation.PSCredential]$objCredential)
            Mock Test-WSMan { throw 'refused' }
            Mock Invoke-ActionDeviceScript { throw 'must not run' }
            $obj = Get-DeviceInspectorConnectionProbe -ComputerName 'WS01' -Credential $objCredential
            $obj.Connected | Should -BeFalse
            $obj.AuthenticationMode | Should -Be 'Given user'
            $obj.Detail | Should -Be 'refused'
            $obj.Message | Should -Not -Match 'refused'
        }
    }
    It 'gives the probe and the hardware facts, and keeps a hardware failure apart' {
        InModuleScope DeviceInspectorCommon {
            Mock Test-WSMan { [pscustomobject]@{ ProtocolVersion = 'p'; ProductVendor = 'v'; ProductVersion = 'OS: 10 SP: 0.0 Stack: 3.0' } }
            Mock Invoke-ActionDeviceScript { @{ HostName = 'WS01'; ClientVersion = '5.00.1'; Problems = @(); ProblemDetail = @() } }
            Mock Get-DeviceInspectorHardwareFact { throw 'no hardware' }
            $obj = Get-DeviceInspectorDossier -ComputerName 'WS01'
            $obj.Probe.Connected | Should -BeTrue
            $obj.Probe.ClientVersion | Should -Be '5.00.1'
            $obj.Probe.AuthenticationMode | Should -Be 'Signed-in user'
            $obj.Hardware | Should -BeNullOrEmpty
            $obj.HardwareError | Should -Be 'no hardware'
        }
    }
}

Describe 'Share session' {
    It 'opens and closes IPC$ and puts no password in the result' {
        InModuleScope DeviceInspectorCommon -Parameters @{ objCredential = $script:objCredential } {
            param([System.Management.Automation.PSCredential]$objCredential)
            Mock New-SmbMapping { }
            Mock Remove-SmbMapping { }
            $obj = Connect-DeviceInspectorShare -ComputerName 'WS01' -Credential $objCredential
            $obj.Succeeded | Should -BeTrue
            $obj.RemotePath | Should -Be '\\WS01\IPC$'
            ($obj | ConvertTo-Json) | Should -Not -Match 'not-a-real-password'
            Disconnect-DeviceInspectorShare -RemotePath $obj.RemotePath | Should -BeTrue
            Should -Invoke New-SmbMapping -Times 1
            Should -Invoke Remove-SmbMapping -Times 1
        }
    }
}

Describe 'About' {
    It 'reads the version of the start script, the license and the components' {
        $obj = Get-DeviceInspectorAbout
        $obj.Version | Should -Match '^\d{4}\.\d{2}\.\d{2}\.\d{4}$'
        $obj.BuildDate | Should -Match '^\d{4}-\d{2}-\d{2}$'
        $obj.LicenseName | Should -Be 'MIT License'
        $obj.Copyright | Should -Match '^Copyright'
        $obj.Components | Should -Contain 'MahApps.Metro'
    }
    It 'checks the four prerequisites' {
        $arr = @(Get-DeviceInspectorPrerequisite)
        $arr.Count | Should -Be 4
        ($arr | Where-Object Name -eq 'Application Libraries').Met | Should -BeTrue
    }
    It 'gives the address in a dry run and opens it otherwise' {
        InModuleScope DeviceInspectorCommon {
            Mock Start-DeviceInspectorBrowser { }
            Open-DeviceInspectorProjectPage -Page Readme -DryRun | Should -Match '^https://github\.com/'
            Should -Invoke Start-DeviceInspectorBrowser -Times 0
            Open-DeviceInspectorProjectPage -Page Repository | Out-Null
            Should -Invoke Start-DeviceInspectorBrowser -Times 1
        }
    }
}

Describe 'Console menu entry' {
    BeforeAll {
        $script:strConsole = Join-Path $TestDrive 'AdminConsole'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:strConsole 'XmlStorage\Extensions\Actions') -Force
        $script:strApplication = Join-Path $TestDrive 'Tools & More'
        $null = New-Item -ItemType Directory -Path $script:strApplication
        Set-Content -LiteralPath (Join-Path $script:strApplication 'start-deviceinspector.ps1') -Value 'param([string]$ComputerName)'
    }
    It 'refuses while the start script takes no -ComputerName' {
        $strOld = Join-Path $TestDrive 'old'
        $null = New-Item -ItemType Directory -Path $strOld
        Set-Content -LiteralPath (Join-Path $strOld 'start-deviceinspector.ps1') -Value '[CmdletBinding()]', 'param()'
        foreach ($strPath in $strOld, (Join-Path $TestDrive 'no-script')) {
            $obj = Register-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole -ApplicationPath $strPath
            $obj.Succeeded | Should -BeFalse
            @($obj.Files).Count | Should -Be 0
        }
        @(Get-ChildItem $script:strConsole -Recurse -File).Count | Should -Be 0
    }
    It 'writes nothing in a dry run' {
        $obj = Register-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole -ApplicationPath $script:strApplication -DryRun
        @($obj.Files).Count | Should -Be 2
        @(Get-ChildItem $script:strConsole -Recurse -File).Count | Should -Be 0
    }
    It 'writes a valid action file for each device node' {
        $obj = Register-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole -ApplicationPath $script:strApplication
        $obj.Succeeded | Should -BeTrue
        foreach ($strFile in $obj.Files) {
            [xml]$xml = Get-Content -LiteralPath $strFile -Raw
            $xml.ActionDescription.Class | Should -Be 'Executable'
            $xml.ActionDescription.Executable.Parameters | Should -BeLike '*-File "*\Tools & More\start-deviceinspector.ps1" -ComputerName "##SUB:Name##"'
        }
    }
    It 'removes its own files and keeps the files of others' {
        $strOther = Join-Path $script:strConsole 'XmlStorage\Extensions\Actions\ed9dee86-eadd-4ac8-82a1-7234a4646e62\Other.xml'
        Set-Content -LiteralPath $strOther -Value '<a/>'
        @((Unregister-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole -DryRun).Files).Count | Should -Be 2
        (Unregister-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole).Succeeded | Should -BeTrue
        Test-Path -LiteralPath $strOther | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:strConsole 'XmlStorage\Extensions\Actions\3fd01cd1-9e01-461e-92cd-94866b8d1f39') | Should -BeFalse
        (Unregister-DeviceInspectorConsoleExtension -ConsoleFolder $script:strConsole).Message | Should -Match 'no menu entry'
    }
    It 'reports a computer with no console' {
        (Register-DeviceInspectorConsoleExtension -ConsoleFolder '').Succeeded | Should -BeFalse
        (Unregister-DeviceInspectorConsoleExtension -ConsoleFolder (Join-Path $TestDrive 'none')).Succeeded | Should -BeFalse
    }
}
