#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'Test values only.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# The catalog, the parameters and the run. No test reaches a device: the remote run is mocked.
# Local pack actions run in a real child process on the test computer and only return text.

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
    $script:strRoot = Join-Path -Path $TestDrive -ChildPath 'pack'
    $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:strRoot -ChildPath 'actions') -Force
    $scriptBlockWrite = { param($Name, $Text) Set-Content -LiteralPath (Join-Path -Path $script:strRoot -ChildPath $Name) -Value $Text -Encoding UTF8 }
    & $scriptBlockWrite 'actions\echo.ps1' 'param([string]$Text, [bool]$Flag) "text=$Text flag=$Flag target=$global:DeviceInspectorTarget pack=$global:DeviceInspectorPack env=$env:P23_TEST_MARK"'
    & $scriptBlockWrite 'actions\mod.psm1' "function Get-Thing { 'from module' }`r`nfunction Get-Fail { throw 'broken' }`r`nfunction Get-Slow { Start-Sleep -Seconds 30 }"
    & $scriptBlockWrite 'audit.psm1' ("function Write-Entry { param(`$Entry) Add-Content -LiteralPath '" + (Join-Path -Path $TestDrive -ChildPath 'audit.txt') + "' -Value (`$Entry.ActionId + ' ' + `$Entry.Outcome) }")
    $hashtableManifest = @{
        schemaVersion = 1; name = 'Contoso Pack'; version = '2'; auditModule = 'audit.psm1'; auditFunction = 'Write-Entry'
        actions       = @(
            @{ name = 'Echo'; category = 'Read'; runsOn = 'local'; requiresSession = $false; confirmationTier = 'none'; scriptFile = 'actions/echo.ps1'; tooltip = 'Returns the values.'
                parameters = @(@{ name = 'Text'; type = 'Text'; required = $true }, @{ name = 'Flag'; type = 'Boolean' })
            }
            @{ name = 'Thing'; category = 'Read'; area = 'Tools'; moduleFile = 'actions/mod.psm1'; function = 'Get-Thing'; confirmationTier = 'destructive' }
            @{ name = 'Fail'; category = 'Read'; runsOn = 'local'; moduleFile = 'actions/mod.psm1'; function = 'Get-Fail'; confirmationTier = 'none' }
            @{ name = 'Slow'; category = 'Read'; runsOn = 'local'; moduleFile = 'actions/mod.psm1'; function = 'Get-Slow'; confirmationTier = 'none' }
            @{ name = 'Other command'; category = 'Read'; runsOn = 'local'; moduleFile = 'actions/mod.psm1'; function = 'Get-Date'; confirmationTier = 'none' }
            @{ name = 'Outside'; category = 'Read'; scriptFile = '../x.ps1' }
            @{ name = 'Bad tier'; category = 'Read'; scriptFile = 'actions/echo.ps1'; confirmationTier = 'low' }
        )
    }
    ConvertTo-Json -InputObject $hashtableManifest -Depth 6 | Set-Content -LiteralPath (Join-Path -Path $script:strRoot -ChildPath 'pack.json') -Encoding UTF8
    $script:objMade = New-DeviceInspectorPackInventory -Path $script:strRoot
}

Describe 'Action catalog' {
    BeforeEach {
        $script:objPolicy = ConvertTo-DeviceInspectorPackPolicy -Enabled $true -PackHash $script:objMade.InventorySha256
        Mock Get-DeviceInspectorPackPolicy { $script:objPolicy }
        Mock Test-DeviceInspectorPackPath { '' }
        Mock Invoke-DeviceInspectorPackTarget { [pscustomobject]@{ Succeeded = $true; Output = 'password=hunter2 done'; Error = '' } }
    }

    It 'lists the built-in and the pack actions and leaves out wrong ones' {
        $objCatalog = Get-DeviceInspectorActionCatalog -PackRoot $script:strRoot -ComputerName 'WS01'
        @($objCatalog.Actions | Where-Object Source -EQ 'Built-in').Count | Should -Be 13
        @($objCatalog.Actions | Where-Object Source -EQ 'Contoso Pack').Count | Should -Be 5
        @($objCatalog.Problems).Count | Should -Be 2
        ($objCatalog.Actions | Where-Object Id -EQ 'contoso-pack.get-thing').Area | Should -Be 'Tools'
        @($objCatalog.Groups).Count | Should -BeGreaterThan 3
    }

    It 'filters by name, category or tooltip' {
        (Get-DeviceInspectorActionCatalog -PackRoot $script:strRoot -Filter 'returns the values').Count | Should -Be 1
        (Get-DeviceInspectorActionCatalog -PackRoot $script:strRoot -Filter 'zzz').Message | Should -Be 'No action matches the filter.'
    }

    It 'states why an action is disabled' {
        $objCatalog = Get-DeviceInspectorActionCatalog -PackRoot $script:strRoot
        $objAction = $objCatalog.Actions | Where-Object Id -EQ 'builtin.machine-policy'
        $objAction.Enabled | Should -BeFalse
        $objAction.TooltipText | Should -Match 'Disabled: Connect to a device first'
        ($objCatalog.Actions | Where-Object Id -EQ 'contoso-pack.echo').Enabled | Should -BeTrue
    }

    It 'has no pack action when the pack is not trusted' {
        $script:objPolicy = ConvertTo-DeviceInspectorPackPolicy -Present $false
        $objCatalog = Get-DeviceInspectorActionCatalog -PackRoot $script:strRoot
        @($objCatalog.Actions | Where-Object Source -NE 'Built-in').Count | Should -Be 0
        @($objCatalog.Problems).Count | Should -Be 1
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -Parameter @{ Text = 'a' }).Status | Should -Be 'Blocked'
    }

    It 'takes no script, command or path from the caller' {
        $arrName = (Get-Command Invoke-DeviceInspectorCatalogAction).Parameters.Keys
        foreach ($strName in 'ScriptBlock', 'Command', 'CommandLine', 'FilePath', 'Text') { $arrName | Should -Not -Contain $strName }
    }

    It 'runs a local action in a child process with typed values' {
        $env:P23_TEST_MARK = 'leaked'
        try {
            $strText = "a'; Write-Output injected; '"
            $objResult = Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -ComputerName 'WS01' -Parameter @{ Text = $strText; Flag = 'true' }
        } finally {
            Remove-Item -Path 'Env:\P23_TEST_MARK'
        }
        $objResult.Status | Should -Be 'Succeeded'
        $objResult.Output | Should -Be "text=$strText flag=True target=WS01 pack=Contoso Pack env="
    }

    It 'reads the request when the console writes a byte order mark' {
        $objBefore = [System.Console]::InputEncoding
        try {
            [System.Console]::InputEncoding = [System.Text.Encoding]::UTF8
            $objResult = Invoke-DeviceInspectorPackProcess -Text "'done'"
        } finally {
            [System.Console]::InputEncoding = $objBefore
        }
        $objResult.Error | Should -Be ''
        $objResult.Output | Should -Be 'done'
    }

    It 'gives the error text of a child process that returns no result' {
        $objResult = Invoke-DeviceInspectorPackProcess -Text "[System.Console]::Error.WriteLine('child detail'); [System.Environment]::Exit(7)"
        $objResult.Error | Should -Match 'exit code 7\)\. child detail'
        $objResult.Error | Should -Not -Match 'CLIXML'
    }

    It 'keeps non-ASCII values' {
        $strText = 'Gr' + [char]0x00FC + [char]0x00DF + 'e'
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -Parameter @{ Text = $strText }).Output | Should -Match $strText
    }

    It 'reports a failure and a time limit of a local action' {
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.get-fail' -PackRoot $script:strRoot -ComputerName 'WS01').Error | Should -Match 'broken'
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.get-slow' -PackRoot $script:strRoot -ComputerName 'WS01' -TimeoutSeconds 3).Error | Should -Match 'No result'
    }

    It 'runs only a function that the module of the pack defines' {
        $objResult = Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.get-date' -PackRoot $script:strRoot -ComputerName 'WS01'
        $objResult.Status | Should -Be 'Failed'
        $objResult.Error | Should -Match 'does not export'
    }

    It 'needs the confirmation of the level' {
        $hashtableCall = @{ ActionId = 'contoso-pack.get-thing'; PackRoot = $script:strRoot; ComputerName = 'WS01' }
        (Invoke-DeviceInspectorCatalogAction @hashtableCall).Status | Should -Be 'Blocked'
        (Invoke-DeviceInspectorCatalogAction @hashtableCall -Confirmed).Status | Should -Be 'Blocked'
        Should -Invoke Invoke-DeviceInspectorPackTarget -Times 0 -Exactly
        (Invoke-DeviceInspectorCatalogAction @hashtableCall -ConfirmDestructive).Status | Should -Be 'Succeeded'
        Should -Invoke Invoke-DeviceInspectorPackTarget -Times 1 -Exactly -ParameterFilter { $Text -match 'from module' -and $Function -eq 'Get-Thing' }
    }

    It 'connects to nothing on a dry run' {
        (Invoke-DeviceInspectorCatalogAction -ActionId 'builtin.clear-cache' -ComputerName 'WS01' -DryRun -PackRoot $script:strRoot).Status | Should -Be 'Planned'
        Should -Invoke Invoke-DeviceInspectorPackTarget -Times 0 -Exactly
    }

    It 'refuses a run when the pack is not the chosen one' {
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -Parameter @{ Text = 'a' } -PackSha256 ('0' * 64)).Summary | Should -Match 'changed'
    }

    It 'refuses wrong parameter values' {
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot).Summary | Should -Match 'required'
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -Parameter @{ Text = 'a'; Extra = 1 }).Status | Should -Be 'Blocked'
    }

    It 'writes the action log and the pack audit without values or output' {
        $strLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        $objResult = Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.echo' -PackRoot $script:strRoot -Parameter @{ Text = 'MarkerValue' } -LogPath $strLog
        $objResult.AuditError | Should -Be ''
        $strText = Get-Content -LiteralPath $strLog -Raw
        $strText | Should -Match 'Catalog action contoso-pack.echo'
        $strText | Should -Match 'STARTED'
        $strText | Should -Match 'Parameter: Text'
        $strText | Should -Not -Match 'MarkerValue'
        Get-Content -LiteralPath (Join-Path -Path $TestDrive -ChildPath 'audit.txt') -Raw | Should -Match 'contoso-pack.echo Succeeded'
    }

    It 'masks secrets and the connection password' {
        $objCredential = New-Object System.Management.Automation.PSCredential('u', (ConvertTo-SecureString -String 'Sup3rMarker' -AsPlainText -Force))
        (Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.get-thing' -PackRoot $script:strRoot -ComputerName 'WS01' -ConfirmDestructive).Output | Should -Be 'password=*** done'
        Protect-DeviceInspectorPackText -Text 'x Sup3rMarker y' -Credential $objCredential | Should -Be 'x *** y'
    }

    It 'keeps the last 5 runs, newest first' {
        foreach ($intRun in 1..7) { $null = Invoke-DeviceInspectorCatalogAction -ActionId 'contoso-pack.none' -PackRoot $script:strRoot }
        @(Get-DeviceInspectorActionHistory).Count | Should -Be 5
        @(Get-DeviceInspectorActionHistory)[0].Status | Should -Be 'Blocked'
    }

    It 'runs the built-in policy refresh through the function of the tool' {
        Mock Invoke-DeviceInspectorPolicyUpdate { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('s1') } }
        (Invoke-DeviceInspectorCatalogAction -ActionId 'builtin.machine-policy' -ComputerName 'WS01' -PackRoot $script:strRoot).Status | Should -Be 'Succeeded'
        Should -Invoke Invoke-DeviceInspectorPolicyUpdate -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'WS01' }
    }

    It 'asks the question of the level' {
        $objAction = Get-DeviceInspectorBuiltinAction | Where-Object Id -EQ 'builtin.clear-cache'
        Get-DeviceInspectorActionConfirmText -Action $objAction -ComputerName 'WS01' | Should -Match 'WS01.*delete data'
        Get-DeviceInspectorActionConfirmText -Action (Get-DeviceInspectorBuiltinAction)[0] | Should -Be ''
    }

    It 'returns the settings of the trusted pack' {
        (Get-DeviceInspectorPackSetting -PackRoot $script:strRoot).BatchLimit | Should -Be 50
    }
}

Describe 'Parameters' {
    BeforeAll {
        $script:arrDefinition = @(
            @{ name = 'B'; type = 'Boolean' }, @{ name = 'C'; type = 'Choice'; choices = @('One', 'Two') }, @{ name = 'F'; type = 'FilePath' },
            @{ name = 'M'; type = 'Multiline' }, @{ name = 'H'; type = 'HostList' }, @{ name = 'I'; type = 'Integer'; minimum = 1; maximum = 9 },
            @{ name = 'T'; type = 'Text'; required = $true; help = 'h' }
        ) | ForEach-Object { ConvertTo-DeviceInspectorParameterDefinition -Parameter ([pscustomobject]$_) }
    }

    It 'returns typed values' {
        $objCheck = Test-DeviceInspectorParameterValue -Definition $script:arrDefinition -Value @{ B = $false; C = 'two'; F = 'C:\a\b.txt'; M = "a`r`nb"; H = "PC1`r`nPC2, PC1"; I = '5'; T = 'x' }
        $objCheck.Valid | Should -BeTrue
        $objCheck.Values['B'] | Should -BeFalse
        $objCheck.Values['C'] | Should -BeExactly 'Two'
        $objCheck.Values['H'] | Should -Be @('PC1', 'PC2')
        $objCheck.Values['I'] | Should -Be 5
    }

    It 'leaves a value that is not set' {
        (Test-DeviceInspectorParameterValue -Definition $script:arrDefinition -Value @{ T = 'x' }).Values.Keys | Should -Be 'T'
    }

    It 'reports each wrong value' {
        $objCheck = Test-DeviceInspectorParameterValue -Definition $script:arrDefinition -Value @{ B = 'maybe'; C = 'Three'; F = 'b.txt'; H = 'a b'; I = 10 }
        @($objCheck.Errors).Count | Should -Be 6
    }

    It 'requires an existing file for a local path' {
        (Test-DeviceInspectorParameterValue -Definition $script:arrDefinition -Value @{ F = 'C:\no\file.x'; T = 'x' } -LocalPath).Valid | Should -BeFalse
    }

    It 'refuses a definition with <Name>' -ForEach @(
        @{ Name = 'a wrong name'; Json = '{"name":"a b"}' }
        @{ Name = 'a reserved name'; Json = '{"name":"Verbose"}' }
        @{ Name = 'an unknown type'; Json = '{"name":"a","type":"Code"}' }
        @{ Name = 'no choices'; Json = '{"name":"a","type":"Choice"}' }
    ) {
        { ConvertTo-DeviceInspectorParameterDefinition -Parameter ($Json | ConvertFrom-Json) } | Should -Throw
    }

    It 'describes the dialog' {
        $objForm = Get-DeviceInspectorParameterForm -Action ([pscustomobject]@{ Name = 'Echo'; Parameters = $script:arrDefinition }) -ComputerName 'WS01'
        $objForm.Header | Should -Be 'Echo on WS01'
        @($objForm.Fields | Where-Object Browse).Name | Should -Be 'F'
        ($objForm.Fields | Where-Object Name -EQ 'T').Label | Should -Be 'T (required)'
    }
}

}
