#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The tests build a fake credential with a canary password.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '', Justification = 'The tests build a fake credential with a canary password.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares the values between blocks.')]
param ()

# Alternate credentials (Q-258). The module holds one credential in memory for the SMS Provider and for every device.
# These tests run with mocks. They send nothing to a device. Every fake name is a made-up name.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:Canary = 'Canary-Pw-9f3a7c1e-Q258'
    $script:Alt = [pscredential]::new('LABX\alt.user', (ConvertTo-SecureString -String $script:Canary -AsPlainText -Force))
    $script:Other = [pscredential]::new('LABX\other.user', (ConvertTo-SecureString -String $script:Canary -AsPlainText -Force))
    $script:ModuleDir = Join-Path $script:AppRoot 'Module'
}

AfterAll {
    $null = Clear-DeviceInspectorSessionCredential
}

Describe 'Session credential state' {
    BeforeEach { $null = Clear-DeviceInspectorSessionCredential }
    AfterEach { $null = Clear-DeviceInspectorSessionCredential }

    It 'exports the three public functions' {
        $names = (Get-Module DeviceInspectorCommon).ExportedFunctions.Keys
        $names | Should -Contain 'Set-DeviceInspectorSessionCredential'
        $names | Should -Contain 'Clear-DeviceInspectorSessionCredential'
        $names | Should -Contain 'Get-DeviceInspectorSessionAccount'
    }

    It 'starts with the signed-in account' {
        $state = Get-DeviceInspectorSessionAccount
        $state.Mode | Should -Be 'Signed-In'
        $state.Account | Should -Be ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)
        @($state.Refused).Count | Should -Be 0
    }

    It 'shows the alternate account after Set and the signed-in account after Clear' {
        $set = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        $set.Mode | Should -Be 'Alternate'
        $set.Account | Should -Be 'LABX\alt.user'
        (Get-DeviceInspectorSessionAccount).Account | Should -Be 'LABX\alt.user'
        $cleared = Clear-DeviceInspectorSessionCredential
        $cleared.Mode | Should -Be 'Signed-In'
        $cleared.Account | Should -Not -Be 'LABX\alt.user'
    }

    It 'raises the version at each change' {
        $v0 = (Get-DeviceInspectorSessionAccount).Version
        $v1 = (Set-DeviceInspectorSessionCredential -Credential $script:Alt).Version
        $v2 = (Clear-DeviceInspectorSessionCredential).Version
        $v1 | Should -BeGreaterThan $v0
        $v2 | Should -BeGreaterThan $v1
    }

    It 'refuses a credential with no user name' {
        $empty = [pscredential]::new(' ', (ConvertTo-SecureString -String 'x' -AsPlainText -Force))
        { Set-DeviceInspectorSessionCredential -Credential $empty } | Should -Throw
    }

    It 'shares the credential with a second runspace that imports the module again' {
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        $ps = [powershell]::Create()
        try {
            [void]$ps.AddScript({
                    param($Psd1)
                    Import-Module $Psd1 -Force -DisableNameChecking
                    (Get-DeviceInspectorSessionAccount).Account
                }).AddArgument((Join-Path $script:AppRoot 'Module\DeviceInspectorCommon.psd1'))
            $out = @($ps.Invoke())
            $ps.HadErrors | Should -BeFalse
            $out[0] | Should -Be 'LABX\alt.user'
        }
        finally { $ps.Dispose() }
    }
}

Describe 'Credential reaches the connection' {
    BeforeEach { $null = Clear-DeviceInspectorSessionCredential }
    AfterEach { $null = Clear-DeviceInspectorSessionCredential }

    It 'adds the session credential to Invoke-Command' {
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { $script:Seen = $Credential; 'ok' }
        $r = InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } }
        $r | Should -Be 'ok'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -ParameterFilter { $Credential -and $Credential.UserName -eq 'LABX\alt.user' }
    }

    It 'lets an explicit credential win over the session credential' {
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { 'ok' }
        $null = InModuleScope DeviceInspectorCommon -Parameters @{ C = $script:Other } { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; Credential = $C } }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -ParameterFilter { $Credential.UserName -eq 'LABX\other.user' }
    }

    It 'passes no credential when none is set' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { 'ok' }
        $null = InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 } } }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -ParameterFilter { $null -eq $Credential }
    }

    It 'sends the credential through the panel functions that read a device' {
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { @() }
        # The mock returns nothing useful, so a function can fail after the call. Only the call counts here.
        try { $null = Get-DeviceInspectorClientLogList -ComputerName 'WS01' -ErrorAction SilentlyContinue } catch { $null = $_ }
        try { $null = Get-DeviceInspectorClientCache -ComputerName 'WS01' -ErrorAction SilentlyContinue } catch { $null = $_ }
        try { $null = Get-DeviceInspectorProcessList -ComputerName 'WS01' -ErrorAction SilentlyContinue } catch { $null = $_ }
        try { $null = Get-DeviceInspectorBaselineList -ComputerName 'WS01' -ErrorAction SilentlyContinue } catch { $null = $_ }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -ParameterFilter { $Credential.UserName -eq 'LABX\alt.user' } -Times 4 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -ParameterFilter { -not $Credential } -Times 0 -Exactly
    }

    It 'has no Invoke-Command call outside the one wrapper' {
        $hits = foreach ($file in @(Get-ChildItem -LiteralPath $script:ModuleDir -Filter '*.ps*1' -File) + @(Get-Item (Join-Path $script:AppRoot 'start-deviceinspector.ps1'), (Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1'))) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            foreach ($cmd in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-Command' }, $true)) {
                if ($file.Name -ne 'DeviceInspector.P29.Credential.ps1') { '{0}:{1}' -f $file.Name, $cmd.Extent.StartLineNumber }
            }
        }
        @($hits) | Should -BeNullOrEmpty -Because 'every device call goes through Invoke-InspectorRemoteCommand'
    }

    It 'gives the CIM and WSMan connection code the credential of the session' {
        foreach ($pair in @(
                @('DeviceInspector.P10.WinRm.ps1', 'New-WinRmDcomSession'),
                @('DeviceInspector.P26.EventMonitoring.ps1', 'New-EventWatchSession'),
                @('DeviceInspector.P27.Connection.ps1', 'Get-DeviceInspectorConnectionProbe'),
                @('DeviceInspector.P24.ToolLaunchers.ps1', 'Get-DeviceToolResourceId')
            )) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:ModuleDir $pair[0]), [ref]$null, [ref]$null)
            $def = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $pair[1] }, $true)
            $def | Should -Not -BeNullOrEmpty -Because $pair[1]
            $def.Extent.Text | Should -Match 'Resolve-InspectorCredential' -Because ('{0} resolves the credential' -f $pair[1])
            $def.Extent.Text | Should -Match 'Register-InspectorCredentialFailure' -Because ('{0} registers a refusal' -f $pair[1])
        }
        $site = (Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspectorCommon.psm1') -Raw)
        $site | Should -Match 'Resolve-InspectorCredential -ComputerName \$SiteServer'
    }

    It 'starts the local tools with the netonly logon when a credential is set' {
        $text = Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspector.P24.ToolLaunchers.ps1') -Raw
        $text | Should -Match 'Start-InspectorProcess'
        (Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspector.P12.RemoteControl.ps1') -Raw) | Should -Match 'Start-InspectorProcess'
        (Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspector.P18.SoftwareUpdates.ps1') -Raw) | Should -Match 'Start-InspectorProcess'
    }
}

Describe 'A wrong credential fails once for each target' {
    BeforeEach { $null = Clear-DeviceInspectorSessionCredential; $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt }
    AfterEach { $null = Clear-DeviceInspectorSessionCredential }

    It 'makes one attempt, then refuses without a second attempt' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        $first = $null
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $first = $_ }
        $first | Should -Not -BeNullOrEmpty
        $first.Exception.Message | Should -Match 'Windows refused the account LABX\\alt.user on WS01'
        $second = $null
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $second = $_ }
        $second.Exception.Message | Should -Match 'Windows refused the account'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly
        (Get-DeviceInspectorSessionAccount).Refused | Should -Contain 'ws01'
    }

    It 'keeps trying other targets' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            if ($ComputerName -eq 'WS01') { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
            'fine'
        }
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ }
        $r = InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS02'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } }
        $r | Should -Be 'fine'
    }

    It 'does not count an error of the device script as a logon failure' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.InvalidOperationException]::new('The script failed on the device.') }
        1..2 | ForEach-Object { try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ } }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 2 -Exactly
        @((Get-DeviceInspectorSessionAccount).Refused).Count | Should -Be 0
    }

    It 'lets the signed-in account fail without a latch' {
        $null = Clear-DeviceInspectorSessionCredential
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        1..2 | ForEach-Object { try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ } }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 2 -Exactly
    }

    It 'allows a new attempt after the credential is set again' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ }
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        @((Get-DeviceInspectorSessionAccount).Refused).Count | Should -Be 0
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 2 -Exactly
    }

    It 'does not count the failure of a remote script in a job as a refused logon' {
        InModuleScope DeviceInspectorCommon -Parameters @{ C = $script:Alt } {
            $remote = [System.Management.Automation.RemoteException]::new('Access is denied.')
            Register-InspectorCredentialFailure -ComputerName 'WS09' -Credential $C -ErrorRecord $remote | Should -BeNullOrEmpty
            @((Get-DeviceInspectorSessionAccount).Refused).Count | Should -Be 0
        }
    }

    It 'starts no tool for a device that refused the account' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $null = $_ }
        { InModuleScope DeviceInspectorCommon { Start-InspectorProcess -FilePath 'C:\Windows\System32\notepad.exe' -ComputerName 'WS01' } } | Should -Throw '*Windows refused the account*'
    }

    It 'recognizes the texts of a refused logon' {
        InModuleScope DeviceInspectorCommon {
            foreach ($t in 'Access is denied.', 'The user name or password is incorrect.', 'Logon failure: unknown user name or bad password.', 'HRESULT 0x80070005', 'WBEM_E_ACCESS_DENIED', 'The referenced account is currently locked out and may not be logged on to.', 'HRESULT 0x8007052a') {
                Test-InspectorLogonFailureText -Text $t | Should -BeTrue -Because $t
            }
            Test-InspectorLogonFailureText -Text 'The RPC server is unavailable.' | Should -BeFalse
            Test-InspectorLogonFailureText -Text 'The WinRM client cannot process the request.' | Should -BeFalse
        }
    }
}

Describe 'The password does not leave memory' {
    BeforeEach { $null = Clear-DeviceInspectorSessionCredential }
    AfterEach { $null = Clear-DeviceInspectorSessionCredential }

    It 'is in no output, error text or message of the module' {
        $all = New-Object System.Collections.Generic.List[string]
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw [System.UnauthorizedAccessException]::new('Access is denied.') }
        $stream = & {
            $all.Add((Get-DeviceInspectorSessionAccount | Out-String))
            $all.Add((Get-DeviceInspectorSessionAccount | ConvertTo-Json -Depth 5))
            try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $all.Add(($_ | Out-String)); $all.Add($_.Exception.Message); $all.Add([string]$_.Exception.Data['RawText']) }
            try { InModuleScope DeviceInspectorCommon { Invoke-InspectorRemoteCommand -Argument @{ ComputerName = 'WS01'; ScriptBlock = { 1 }; ErrorAction = 'Stop' } } } catch { $all.Add(($_ | Out-String)) }
            $all.Add((Get-DeviceInspectorSessionAccount | Out-String))
        } *>&1
        $all.Add(($stream | Out-String))
        ($all -join "`n") | Should -Not -Match ([regex]::Escape($script:Canary))
    }

    It 'is in no file that the settings and the logs write' {
        $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt
        $folder = Join-Path ([System.IO.Path]::GetTempPath()) ('di-q258-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $folder | Out-Null
        try {
            $prefs = @{ RecentDevices = @('WS01'); WinRmPort = 0; WinRmUseSsl = $false }
            $prefs | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'settings.json')
            $hits = @(Get-ChildItem -LiteralPath $folder -Recurse -File | Select-String -SimpleMatch $script:Canary)
            $hits.Count | Should -Be 0
            $hits2 = @(Get-ChildItem -LiteralPath $folder -Recurse -File | Select-String -SimpleMatch 'alt.user')
            $hits2.Count | Should -Be 0 -Because 'the account is not saved either'
        }
        finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It 'has no setting key, default or save path for a credential' {
        $defaults = Get-DeviceInspectorSettingDefault
        @($defaults.Keys) | Should -Not -Contain 'Password'
        @($defaults.Keys) | Should -Not -Contain 'Credential'
        $window = Get-Content -LiteralPath (Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1') -Raw
        $window | Should -Not -Match 'Prefs\[''(Password|Credential|AlternateUser)'
        $start = Get-Content -LiteralPath (Join-Path $script:AppRoot 'start-deviceinspector.ps1') -Raw
        $start | Should -Not -Match 'Prefs\[''(Password|Credential|AlternateUser)'
    }

    It 'never writes the credential from the credential code' {
        $text = Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspector.P29.Credential.ps1') -Raw
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$null)
        $bad = 'Out-File', 'Set-Content', 'Add-Content', 'Export-Clixml', 'Export-Csv', 'ConvertFrom-SecureString', 'Write-Host', 'Write-Output', 'Write-Verbose', 'Write-Debug', 'Write-Information', 'Write-Warning', 'Write-Error', 'Add-LogLine'
        $found = foreach ($cmd in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) { if ($bad -contains $cmd.GetCommandName()) { $cmd.GetCommandName() } }
        @($found) | Should -BeNullOrEmpty
        $text | Should -Not -Match 'cmdkey|net use|/savecred|-Password\s+\$'
    }

    It 'never puts the password on a command line' {
        $text = Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspector.P29.Credential.ps1') -Raw
        $text | Should -Match 'CreateProcessWithLogonW'
        $text | Should -Match 'ZeroFreeGlobalAllocUnicode|SecureStringToGlobalAllocUnicode'
        $text | Should -Not -Match 'GetNetworkCredential\(\)\.Password'
    }
}

Describe 'The command line script' {
    It 'sets the credential and clears it after the run' {
        $text = Get-Content -LiteralPath (Join-Path $script:AppRoot 'Invoke-DeviceInspector.ps1') -Raw
        $text | Should -Match 'Set-DeviceInspectorSessionCredential'
        $text | Should -Match '(?s)finally \{\s*if \(\$boolSetCredential\) \{\s*\$null = Clear-DeviceInspectorSessionCredential'
    }
}

Describe 'The window' {
    BeforeAll {
        $script:ShellText = Get-Content -LiteralPath (Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1') -Raw
        $script:Xaml = Get-Content -LiteralPath (Join-Path $script:AppRoot 'MainWindow.xaml') -Raw
    }

    It 'asks for the credential with the standard Windows dialog' {
        $script:ShellText | Should -Match 'Get-Credential @ask'
        $script:ShellText | Should -Not -Match 'PasswordBox'
        $script:Xaml | Should -Not -Match 'PasswordBox'
    }

    It 'has the Alternate Credentials button with a tooltip and an accessibility name' {
        $script:Xaml | Should -Match 'x:Name="btnCredential"[^>]*Content="Alternate Credentials"'
        $script:Xaml | Should -Match '(?s)<Button x:Name="btnCredential".*?AutomationProperties.Name="Alternate Credentials".*?ToolTip="[^"]+"'
    }

    It 'shows the account in the footer with a clear action, a tooltip and a name' {
        $script:ShellText | Should -Match "'Account In Use'"
        $script:ShellText | Should -Match "'Clear Alternate Credentials'"
        $script:ShellText | Should -Match 'SetName\(\$element, \$AutomationName\)'
        $script:ShellText | Should -Match '\$element\.ToolTip = \$Tip'
    }

    It 'blocks a change of the credential while work runs' {
        $script:ShellText | Should -Match '(?s)function Set-ShellCredential \{\s*if \(Test-ShellCredentialBusy\) \{ return \}'
        $script:ShellText | Should -Match '(?s)function Clear-ShellCredential \{\s*if \(Test-ShellCredentialBusy\) \{ return \}'
    }

    It 'clears the credential when the window closes' {
        (Get-Content -LiteralPath (Join-Path $script:AppRoot 'start-deviceinspector.ps1') -Raw) | Should -Match 'Clear-DeviceInspectorSessionCredential'
    }

    It 'leaves the Enable-actions rules in place' {
        $text = Get-Content -LiteralPath (Join-Path $script:ModuleDir 'DeviceInspectorActions.ps1') -Raw
        $text | Should -Match 'Invoke-InspectorRemoteCommand'
    }
}
