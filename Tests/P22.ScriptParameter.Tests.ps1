#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The page functions under test read the preferences from the global variable Prefs.')]
param ()

# The parameters that the Scripts page passes to a library script (W-19). The reinstall script gets the Client Reinstall
# values, a script with another mandatory parameter is not runnable from the page, and a run with a missing mandatory value
# is blocked before it connects to a device. No test reaches a device: the job starter is mocked.

BeforeDiscovery {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

InModuleScope -ModuleName DeviceInspectorCommon {

BeforeAll {
    $script:strRepository = Split-Path -Path $PSScriptRoot -Parent
    $script:arrShipped = @(Get-DeviceInspectorScriptLibrary -Tier Shipped)
    function Get-ShippedEntry([string]$Name) { $script:arrShipped | Where-Object { $_.Name -eq $Name } }
    function New-Settings { @{ ReinstallManagementPoint = 'mp01.contoso.com'; ReinstallSiteCode = 'MCM'; ReinstallSource = ''; ReinstallArgument = ''; ReinstallUsePkiCert = $false; ReinstallNoCrlCheck = $false } }
}

Describe 'Mandatory parameters of a script text' {
    It 'finds <Case>' -ForEach @(
        @{ Case = 'no param block'; Text = 'Get-Date'; Expected = @() }
        @{ Case = 'no mandatory parameter'; Text = 'param([string]$Name, [switch]$Force) $Name'; Expected = @() }
        @{ Case = 'Mandatory = $true'; Text = 'param([Parameter(Mandatory = $true)][string]$Name, [string]$Other) $Name'; Expected = @('Name') }
        @{ Case = 'Mandatory with no value'; Text = 'param([Parameter(Mandatory)][string]$Name) $Name'; Expected = @('Name') }
        @{ Case = 'Mandatory = $false'; Text = 'param([Parameter(Mandatory = $false)][string]$Name) $Name'; Expected = @() }
        @{ Case = 'two parameters'; Text = "[CmdletBinding()]`r`nparam([Parameter(Mandatory = `$true)][string]`$A, [Parameter(Position = 1, Mandatory = `$true)][int]`$B)"; Expected = @('A', 'B') }
        @{ Case = 'a parameter in a nested function only'; Text = 'function f { param([Parameter(Mandatory)]$X) } f 1'; Expected = @() }
    ) {
        $arrFound = @(Get-DeviceInspectorScriptMandatoryParameter -Text $Text)
        $arrFound.Count | Should -Be @($Expected).Count
        if (@($Expected).Count -gt 0) { $arrFound | Should -Be $Expected }
    }

    It 'returns an empty array for an empty text and does not stop for a text that does not parse' {
        @(Get-DeviceInspectorScriptMandatoryParameter -Text '').Count | Should -Be 0
        { Get-DeviceInspectorScriptMandatoryParameter -Text 'param([Parameter(Mandatory = $true) $Broken' } | Should -Not -Throw
    }
}

Describe 'Library entries and the shipped scripts' {
    It 'marks the mandatory parameters of every shipped script, and exactly three shipped scripts have one' {
        $script:arrShipped.Count | Should -Be 67
        foreach ($objEntry in $script:arrShipped) { $objEntry.PSObject.Properties.Name | Should -Contain 'MandatoryParameter' -Because $objEntry.Name }
        $arrWith = @($script:arrShipped | Where-Object { @($_.MandatoryParameter).Count -gt 0 } | ForEach-Object { $_.Name } | Sort-Object)
        $arrWith | Should -Be @('Reinstall the client', 'Remove expired certificates and apply Group Policy', 'Reset the restart countdown')
        (Get-ShippedEntry 'Reinstall the client').MandatoryParameter | Should -Be @('SiteCode', 'ManagementPoint')
    }

    It 'marks the mandatory parameters of an editor script' {
        (New-DeviceInspectorEditorScript -Name 'e' -Text 'param([Parameter(Mandatory)]$Name) $Name').MandatoryParameter | Should -Be @('Name')
        @((New-DeviceInspectorEditorScript -Name 'e' -Text 'Get-Date').MandatoryParameter).Count | Should -Be 0
    }
}

Describe 'Parameters that the page passes' {
    It 'passes nothing to a script with no mandatory parameter' {
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry 'Get free disk space') -Settings (New-Settings)
        $objPlan.Kind | Should -Be 'None'
        $objPlan.Runnable | Should -BeTrue
        $objPlan.Parameter.Count | Should -Be 0
    }

    It 'passes nothing to a row that has no list of mandatory parameters' {
        $objPlan = Get-DeviceInspectorScriptParameter -Script ([pscustomobject]@{ Name = 'Stub'; Tier = 'User' }) -Settings (New-Settings)
        $objPlan.Runnable | Should -BeTrue
    }

    It 'gives the reinstall script the Client Reinstall values of the settings' {
        $hashtableSettings = New-Settings
        $hashtableSettings['ReinstallUsePkiCert'] = $true
        $hashtableSettings['ReinstallSource'] = '\\dp01\client'
        $hashtableSettings['ReinstallArgument'] = '/skipprereq:silverlight.exe SMSCACHESIZE=10240'
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry 'Reinstall the client') -Settings $hashtableSettings
        $objPlan.Kind | Should -Be 'Supplied'
        $objPlan.Runnable | Should -BeTrue
        $objPlan.Parameter['SiteCode'] | Should -Be 'MCM'
        $objPlan.Parameter['ManagementPoint'] | Should -Be 'mp01.contoso.com'
        $objPlan.Parameter['Source'] | Should -Be '\\dp01\client'
        $objPlan.Parameter['SetupArgument'] | Should -Be '/skipprereq:silverlight.exe SMSCACHESIZE=10240'
        $objPlan.Parameter['UsePkiCert'] | Should -BeTrue
        $objPlan.Parameter.ContainsKey('NoCrlCheck') | Should -BeFalse
    }

    It 'takes the management point and the site code of the Setup part of the page before the saved ones' {
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry 'Reinstall the client') -Settings (New-Settings) -ManagementPoint ' mp02.contoso.com ' -SiteCode 'PS1'
        $objPlan.Parameter['ManagementPoint'] | Should -Be 'mp02.contoso.com'
        $objPlan.Parameter['SiteCode'] | Should -Be 'PS1'
    }

    It 'takes the values of the page when Options has none' {
        $hashtableSettings = New-Settings
        $hashtableSettings['ReinstallManagementPoint'] = ''
        $hashtableSettings['ReinstallSiteCode'] = ''
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry 'Reinstall the client') -Settings $hashtableSettings -ManagementPoint 'mp03.contoso.com' -SiteCode 'XYZ'
        $objPlan.Runnable | Should -BeTrue
        $objPlan.Parameter['SiteCode'] | Should -Be 'XYZ'
    }

    It 'is not runnable and says what is missing when <Case>' -ForEach @(
        @{ Case = 'no management point'; Mp = ''; Site = 'MCM'; Say = 'the management point' }
        @{ Case = 'no site code'; Mp = 'mp01.contoso.com'; Site = ''; Say = 'the site code' }
        @{ Case = 'a site code of two characters'; Mp = 'mp01.contoso.com'; Site = 'MC'; Say = 'the site code' }
        @{ Case = 'neither'; Mp = ''; Site = ''; Say = 'the management point and the site code' }
    ) {
        $hashtableSettings = New-Settings
        $hashtableSettings['ReinstallManagementPoint'] = $Mp
        $hashtableSettings['ReinstallSiteCode'] = $Site
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry 'Reinstall the client') -Settings $hashtableSettings
        $objPlan.Kind | Should -Be 'Missing'
        $objPlan.Runnable | Should -BeFalse
        $objPlan.Reason | Should -BeLike "*$Say*"
        $objPlan.Reason | Should -BeLike '*Options*'
        $objPlan.Parameter.Count | Should -Be 0
    }

    It 'marks <Name> as not runnable from the page, with a plain reason' -ForEach @(
        @{ Name = 'Remove expired certificates and apply Group Policy'; Parameter = 'IssuerLike' }
        @{ Name = 'Reset the restart countdown'; Parameter = 'Minutes' }
    ) {
        $objPlan = Get-DeviceInspectorScriptParameter -Script (Get-ShippedEntry $Name) -Settings (New-Settings) -ManagementPoint 'mp01.contoso.com' -SiteCode 'MCM'
        $objPlan.Kind | Should -Be 'Unsupported'
        $objPlan.Runnable | Should -BeFalse
        $objPlan.Reason | Should -BeLike "*$Name*"
        $objPlan.Reason | Should -BeLike "*$Parameter*"
        $objPlan.Reason | Should -BeLike '*PowerShell console on the device*'
        $objPlan.Parameter.Count | Should -Be 0
    }

    It 'does not give the reinstall values to another script that has the same name in another tier' {
        $objEntry = [pscustomobject]@{ Name = 'Reinstall the client'; Tier = 'User'; RelativePath = 'DO/Reinstall the client.ps1'; MandatoryParameter = [string[]]@('SiteCode', 'ManagementPoint') }
        (Get-DeviceInspectorScriptParameter -Script $objEntry -Settings (New-Settings)).Kind | Should -Be 'Unsupported'
    }

    It 'marks an editor script with a mandatory parameter as not runnable' {
        $objScript = New-DeviceInspectorEditorScript -Name 'Needs a name' -Text 'param([Parameter(Mandatory)][string]$Name) $Name'
        (Get-DeviceInspectorScriptParameter -Script $objScript -Settings (New-Settings)).Kind | Should -Be 'Unsupported'
    }

    It 'returns only names that are parameters of the reinstall script, and every mandatory one' {
        $hashtableSettings = New-Settings
        $hashtableSettings['ReinstallUsePkiCert'] = $true
        $hashtableSettings['ReinstallNoCrlCheck'] = $true
        $hashtableSettings['ReinstallSource'] = 'D:\ccm'
        $hashtableSettings['ReinstallArgument'] = '/skipprereq:x.exe'
        $objEntry = Get-ShippedEntry 'Reinstall the client'
        $objPlan = Get-DeviceInspectorScriptParameter -Script $objEntry -Settings $hashtableSettings
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($objEntry.FullPath, [ref]$null, [ref]$null)
        $arrName = @($objAst.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($strKey in $objPlan.Parameter.Keys) { $arrName | Should -Contain $strKey }
        foreach ($strName in $objEntry.MandatoryParameter) { $objPlan.Parameter.Keys | Should -Contain $strName }
    }
}

Describe 'A run with a mandatory parameter' {
    BeforeEach {
        $script:objPolicy = New-DeviceInspectorScriptPolicy -AllowUnsigned
        $script:strLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        Mock Start-DeviceInspectorScriptJob { Start-Job -ScriptBlock $script:scriptBlockP22Remote -ArgumentList $Text, $Parameter }
    }

    It 'is blocked before a device is contacted when the value is missing' {
        $objScript = New-DeviceInspectorEditorScript -Name 'Needs a name' -Text 'param([Parameter(Mandatory)][string]$Name) $Name'
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -LogPath $script:strLog
        $objRun.Allowed | Should -BeFalse
        $objRun.Results.Status | Should -Be 'Blocked'
        $objRun.Results.Detail | Should -BeLike '*needs a value for Name*'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }

    It 'is blocked in a dry run too, so that the plan does not promise a run' {
        $objScript = New-DeviceInspectorEditorScript -Name 'Needs a name' -Text 'param([Parameter(Mandatory)][string]$Name) $Name'
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -DryRun
        $objRun.Results.Status | Should -Be 'Blocked'
    }

    It 'runs when the value is passed' {
        $objScript = New-DeviceInspectorEditorScript -Name 'Needs a name' -Text 'param([Parameter(Mandatory)][string]$Name) "hello $Name"'
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -Parameter @{ Name = 'Ada' }
        $objRun.Results.Status | Should -Be 'Succeeded'
        $objRun.Results.Output | Should -Be 'hello Ada'
    }

    It 'sends the values of the page adapter to the device job' {
        $objScript = New-DeviceInspectorEditorScript -Name 'Needs a name' -Text 'param([Parameter(Mandatory)][string]$Name) "hello $Name"'
        $objRecord = Invoke-DeviceInspectorPageScript -ComputerName 'WS01' -Script $objScript -Policy $script:objPolicy -Parameter @{ Name = 'Grace' }
        $objRecord.Succeeded | Should -BeTrue
        @($objRecord.ResultRows)[0].Output | Should -Be 'hello Grace'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 1 -Exactly -ParameterFilter { $Parameter['Name'] -eq 'Grace' }
    }

    It 'blocks the shipped reinstall script when the page passes no value, and sends the Client Reinstall values when it does' {
        $objEntry = Get-ShippedEntry 'Reinstall the client'
        $objBlocked = Invoke-DeviceInspectorScript -Script $objEntry -ComputerName 'WS01' -Policy $script:objPolicy -ConfirmDisruptive -DryRun
        $objBlocked.Results.Status | Should -Be 'Blocked'
        $objBlocked.Results.Detail | Should -BeLike '*SiteCode*'
        $objPlan = Get-DeviceInspectorScriptParameter -Script $objEntry -Settings (New-Settings)
        $objPlanned = Invoke-DeviceInspectorScript -Script $objEntry -ComputerName 'WS01' -Policy $script:objPolicy -Parameter $objPlan.Parameter -ConfirmDisruptive -DryRun
        $objPlanned.Results.Status | Should -Be 'Planned'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }
}

Describe 'The Scripts page' {
    BeforeAll {
        $script:objPageAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRepository -ChildPath 'DeviceInspector.AdminPages.ps1'), [ref]$null, [ref]$null)
        function Get-PageFunction([string]$Name) { $script:objPageAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true) }
    }

    It 'builds the plan from the settings and from the boxes of the Setup part' {
        $strText = (Get-PageFunction 'Get-ScriptParameterPlan').Extent.Text
        $strText | Should -Match 'Get-DeviceInspectorScriptParameter'
        $strText | Should -Match '\$global:Prefs'
        $strText | Should -Match 'txtSetupMp'
        $strText | Should -Match 'txtSetupCode'
    }

    It 'stops a run that has no plan before the confirmation, and passes the parameter values to the run' {
        $strText = (Get-PageFunction 'Invoke-ScriptRun').Extent.Text
        $strText | Should -Match '\$plan = Get-ScriptParameterPlan'
        $strText | Should -Match 'if \(-not \$plan\.Runnable\)'
        $strText | Should -Match 'Parameter = \$plan\.Parameter'
        $strText.IndexOf('if (-not $plan.Runnable)') | Should -BeLessThan $strText.IndexOf('Invoke-DeviceAction')
    }

    It 'keeps the run buttons off for a script that the page cannot give its parameters' {
        $strText = (Get-PageFunction 'Update-AdminControlState').Extent.Text
        $strText | Should -Match "\.Kind -eq 'Unsupported'"
        $strText | Should -Match 'btnScriptRun\.IsEnabled = .*-not \$scriptReason'
        $strText | Should -Match 'btnScriptRunList\.IsEnabled = .*-not \$scriptReason'
    }

    Context 'A run on a list of devices' {
        BeforeAll {
            foreach ($strFunction in 'Set-SetupBox', 'Get-ScriptParameterPlan', 'Get-ScriptSetupConfirmLine') {
                . ([scriptblock]::Create((Get-PageFunction $strFunction).Extent.Text))
            }
        }

        BeforeEach {
            $global:Prefs = New-Settings
            $script:txtSetupMp = [pscustomobject]@{ Text = '' }
            $script:txtSetupCode = [pscustomobject]@{ Text = '' }
            $script:SetupFilling = $false
            $script:SetupTyped = @{ Mp = $false; Code = $false }
            $script:objReinstall = $script:arrShipped | Where-Object { $_.Name -eq 'Reinstall the client' }
        }

        AfterAll { Remove-Variable -Name Prefs -Scope Global -ErrorAction SilentlyContinue }

        It 'does not take the values that were read from the inspected device' {
            Set-SetupBox -ManagementPoint 'device-mp.contoso.com' -SiteCode 'DEV'
            $objList = Get-ScriptParameterPlan -Script $script:objReinstall -Listed
            $objList.Parameter['ManagementPoint'] | Should -Be 'mp01.contoso.com'
            $objList.Parameter['SiteCode'] | Should -Be 'MCM'
            $objOne = Get-ScriptParameterPlan -Script $script:objReinstall
            $objOne.Parameter['ManagementPoint'] | Should -Be 'device-mp.contoso.com'
            $objOne.Parameter['SiteCode'] | Should -Be 'DEV'
        }

        It 'takes a value that the person typed after the boxes were filled, and only that value' {
            Set-SetupBox -ManagementPoint 'device-mp.contoso.com' -SiteCode 'DEV'
            $script:txtSetupCode.Text = 'ABC'
            $script:SetupTyped.Code = $true
            $objList = Get-ScriptParameterPlan -Script $script:objReinstall -Listed
            $objList.Parameter['ManagementPoint'] | Should -Be 'mp01.contoso.com'
            $objList.Parameter['SiteCode'] | Should -Be 'ABC'
        }

        It 'starts a new fill with no typed value' {
            $script:SetupTyped = @{ Mp = $true; Code = $true }
            Set-SetupBox -ManagementPoint 'other.contoso.com' -SiteCode 'OTH'
            $script:SetupTyped.Mp | Should -BeFalse
            $script:SetupTyped.Code | Should -BeFalse
            $script:SetupFilling | Should -BeFalse
        }

        It 'is not runnable for a list when Options hold no value and the person typed none' {
            $global:Prefs['ReinstallManagementPoint'] = ''
            $global:Prefs['ReinstallSiteCode'] = ''
            Set-SetupBox -ManagementPoint 'device-mp.contoso.com' -SiteCode 'DEV'
            $objList = Get-ScriptParameterPlan -Script $script:objReinstall -Listed
            $objList.Runnable | Should -BeFalse
            $objList.Parameter.Count | Should -Be 0
        }

        It 'names the management point, the site code and the device count in the confirmation' {
            $objList = Get-ScriptParameterPlan -Script $script:objReinstall -Listed
            $strLine = Get-ScriptSetupConfirmLine -Parameter $objList.Parameter -DeviceCount 3
            $strLine | Should -Be 'Management point: mp01.contoso.com. Site code: MCM. The run uses these two values on all 3 devices.'
            (Get-ScriptSetupConfirmLine -Parameter $objList.Parameter -DeviceCount 1) | Should -BeLike '*on the device.'
            Get-ScriptSetupConfirmLine -Parameter @{} -DeviceCount 3 | Should -Be ''
        }

        It 'uses the plan of the list and the confirmation line in the run function, and clears the flags with the boxes' {
            $strRun = (Get-PageFunction 'Invoke-ScriptRun').Extent.Text
            $strRun | Should -Match 'Get-ScriptParameterPlan -Script \$item -Listed:\$Listed'
            $strRun | Should -Match 'Get-ScriptSetupConfirmLine -Parameter \$plan\.Parameter -DeviceCount \$targets\.Count'
            $strRun | Should -Match '\$message \+= \[Environment\]::NewLine \+ \$setupLine'
            $strRun.IndexOf('$message +=') | Should -BeLessThan $strRun.IndexOf('Invoke-DeviceAction')
            $strAst = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath 'DeviceInspector.AdminPages.ps1'))
            $strAst | Should -Match 'Set-SetupBox -ManagementPoint '''' -SiteCode '''''
            $strAst | Should -Match '\$txtSetupMp\.Add_TextChanged\(\{ if \(-not \$script:SetupFilling\) \{ \$script:SetupTyped\.Mp = \$true \} \}\)'
            $strAst | Should -Match '\$txtSetupCode\.Add_TextChanged\(\{ if \(-not \$script:SetupFilling\) \{ \$script:SetupTyped\.Code = \$true \} \}\)'
        }
    }
}

}
