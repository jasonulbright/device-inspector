#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'The tests build a fake credential with a canary password.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares the values between blocks.')]
param ()

# The action log and the confirmations name the account that performs the action (Q-294).
# These tests run with mocks. They send nothing to a device or to a site.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:Canary = 'Canary-Pw-9f3a7c1e-Q294'
    $script:Alt = [pscredential]::new('LABX\alt.user', (ConvertTo-SecureString -String $script:Canary -AsPlainText -Force))
    $script:Other = [pscredential]::new('LABX\other.user', (ConvertTo-SecureString -String $script:Canary -AsPlainText -Force))
    $script:SignedIn = '{0}\{1}' -f [System.Environment]::UserDomainName, [System.Environment]::UserName
}

AfterAll {
    $null = Clear-DeviceInspectorSessionCredential
}

Describe 'Account of an action record' {
    BeforeEach { $null = Set-DeviceInspectorSessionCredential -Credential $script:Alt }
    AfterEach { $null = Clear-DeviceInspectorSessionCredential }

    It 'names the alternate account of the session, and the log holds no password' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('step') } }
        $record = Invoke-DeviceInspectorPolicyUpdate -ComputerName 'WS01'
        $record.Account | Should -Be 'LABX\alt.user'
        $path = Join-Path $TestDrive 'actions.log'
        $null = Write-DeviceInspectorActionLog -Path $path -Result $record
        $text = Get-Content -LiteralPath $path -Raw
        $text | Should -Match ([regex]::Escape(' | LABX\alt.user | WS01 | '))
        $text | Should -Not -Match $script:Canary
    }

    It 'names the explicit credential of a call, also when the run fails' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'The device does not answer.' }
        (Invoke-DeviceInspectorPolicyUpdate -ComputerName 'WS01' -Credential $script:Other).Account | Should -Be 'LABX\other.user'
    }

    It 'names the signed-in account when no credential applies' {
        $null = Clear-DeviceInspectorSessionCredential
        (New-DeviceInspectorActionRecord -Action 'Test' -ComputerName 'WS01' -DryRun $true -Succeeded $true -Summary 'ok' -Steps @()).Account | Should -Be $script:SignedIn
    }

    It 'names the signed-in account for a site change when the SMS Provider is this computer' {
        $local = Invoke-DeviceInspectorCollectionChange -ComputerName 'WS01' -SiteServer $env:COMPUTERNAME -SiteCode 'XYZ' -CollectionId 'SMS00001' -Operation Add
        $local.Account | Should -Be $script:SignedIn
        $remote = Invoke-DeviceInspectorCollectionChange -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -CollectionId 'SMS00001' -Operation Add
        $remote.Account | Should -Be 'LABX\alt.user'
    }

    It 'gives <Expected> for <Function> on <Target>' -ForEach @(
        @{ Function = 'Invoke-DeviceInspectorPolicyUpdate'; Target = 'WS01'; Parameter = @{}; Expected = 'alternate' }
        @{ Function = 'Install-DeviceInspectorUpdate'; Target = 'WS01'; Parameter = @{}; Expected = 'signed-in' }
        @{ Function = 'Invoke-DeviceInspectorPagePackInstall'; Target = 'WS01'; Parameter = @{}; Expected = 'signed-in' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'WS01'; Parameter = @{ Name = 'RemoteDesktop' }; Expected = 'alternate' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'WS01'; Parameter = @{ Name = 'AmtKvm' }; Expected = 'signed-in' }
        @{ Function = 'Open-DeviceInspectorFolder'; Target = 'localhost'; Parameter = @{}; Expected = 'signed-in' }
        @{ Function = 'Invoke-DeviceInspectorPageCatalogAction'; Target = 'WS01'; Parameter = @{ RunsOn = 'Local' }; Expected = 'signed-in' }
        @{ Function = 'Invoke-DeviceInspectorPageCatalogAction'; Target = 'WS01'; Parameter = @{ RunsOn = 'Target' }; Expected = 'alternate' }
        @{ Function = 'Remove-DeviceInspectorSiteDevice'; Target = 'WS01'; Parameter = @{ SiteServer = 'sms01' }; Expected = 'alternate' }
        @{ Function = 'Remove-DeviceInspectorSiteDevice'; Target = 'WS01'; Parameter = @{ SiteServer = 'localhost' }; Expected = 'signed-in' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'localhost'; Parameter = @{ Name = 'ResourceExplorer'; SiteServer = 'sms01' }; Expected = 'alternate' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'WS01'; Parameter = @{ Name = 'ResourceExplorer'; SiteServer = 'localhost' }; Expected = 'signed-in' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'localhost'; Parameter = @{ Name = 'StatusMessageViewer'; SiteServer = 'sms01' }; Expected = 'alternate' }
        @{ Function = 'Start-DeviceInspectorTool'; Target = 'WS01'; Parameter = @{ Name = 'StatusMessageViewer'; SiteServer = 'localhost' }; Expected = 'signed-in' }
        @{ Function = 'Start-DeviceInspectorRemoteControl'; Target = 'localhost'; Parameter = @{ SiteServer = 'sms01' }; Expected = 'alternate' }
        @{ Function = 'Start-DeviceInspectorRemoteControl'; Target = 'WS01'; Parameter = @{ SiteServer = 'localhost' }; Expected = 'alternate' }
        @{ Function = 'Start-DeviceInspectorRemoteControl'; Target = 'localhost'; Parameter = @{ SiteServer = 'localhost' }; Expected = 'signed-in' }
    ) {
        $want = $(if ($Expected -eq 'alternate') { 'LABX\alt.user' } else { $script:SignedIn })
        Get-DeviceInspectorActionAccount -Function $Function -ComputerName $Target -Parameter $Parameter | Should -Be $want
    }

    It 'records the SMS Provider account for <Name> when the SMS Provider is <Provider>' -ForEach @(
        @{ Name = 'ResourceExplorer'; Provider = 'sms01'; Target = 'localhost'; Expected = 'alternate' }
        @{ Name = 'StatusMessageViewer'; Provider = 'localhost'; Target = 'WS01'; Expected = 'signed-in' }
    ) {
        $want = $(if ($Expected -eq 'alternate') { 'LABX\alt.user' } else { $script:SignedIn })
        (Start-DeviceInspectorTool -Name $Name -ComputerName $Target -SiteServer $Provider -SiteCode 'XYZ' -ResourceId 1 -DryRun).Account | Should -Be $want
    }

    It 'records the user name of a remote console, with and without a session credential' {
        (Open-DeviceInspectorRemoteConsole -ComputerName 'WS01' -UserName 'LABX\other.user' -DryRun).Account | Should -Be 'LABX\other.user'
        $null = Clear-DeviceInspectorSessionCredential
        (Open-DeviceInspectorRemoteConsole -ComputerName 'WS01' -UserName 'LABX\other.user' -DryRun).Account | Should -Be 'LABX\other.user'
    }

    It 'keeps the account of a run for its close line' {
        $run = New-DeviceInspectorActionRun -ActionId 'abc12345' -Action 'Test' -ComputerName 'WS01' -DryRun $false -Account 'LABX\other.user'
        $path = Join-Path $TestDrive 'close.log'
        $null = Write-DeviceInspectorCloseLog -Path $path -Run $run
        Get-Content -LiteralPath $path -Raw | Should -Match ([regex]::Escape(' | LABX\other.user | WS01 | '))
    }
}

Describe 'Window texts that name the acting account' {
    BeforeAll {
        $script:Sources = @(Get-ChildItem -Path (Join-Path $script:AppRoot '*.ps1') -File) + @(Get-ChildItem -Path (Join-Path $script:AppRoot 'Module\*.ps*1') -File)
    }

    It 'has no text that calls the account of an action your account' {
        $hits = @($script:Sources | Select-String -Pattern '(as|with) your (account|permissions)|your account rights|your rights on the site' | ForEach-Object { '{0}:{1}' -f $_.Filename, $_.LineNumber })
        $hits | Should -BeNullOrEmpty
    }

    It 'gives the account to each record that the window makes' {
        $hits = @(Get-Item (Join-Path $script:AppRoot 'start-deviceinspector.ps1'), (Join-Path $script:AppRoot 'DeviceInspector.AdminPages.ps1') |
                Select-String -Pattern 'New-DeviceInspectorActionRecord ' | Where-Object { $_.Line -notmatch ' -Account ' } | ForEach-Object { '{0}:{1}' -f $_.Filename, $_.LineNumber })
        $hits | Should -BeNullOrEmpty
    }
}
