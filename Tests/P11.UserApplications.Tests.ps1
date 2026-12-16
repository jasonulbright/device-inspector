#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Applications of a user (Module\DeviceInspector.P11.UserApplications.ps1). The file is
# dot-sourced into the module. No test reaches a device or a site: the connection
# functions, the CIM, task, registry and site cmdlets are mocked.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P11.UserApplications.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    InModuleScope DeviceInspectorCommon {
        # Stand-ins for the site cmdlets, so that they can be mocked without a console.
        function script:Get-CMDevice { [CmdletBinding()] param ($Name, [switch]$Fast, [switch]$DisableWildcardHandling) }
        function script:Get-CMApplication { [CmdletBinding()] param ($Name, $ModelName, [switch]$Fast, [switch]$DisableWildcardHandling) }
        function script:Get-CMApplicationDeployment { [CmdletBinding()] param ($Name, [switch]$DisableWildcardHandling) }
        function script:Get-CMApprovalRequest { [CmdletBinding()] param ($ModelName, $User) }
        function script:Deny-CMApprovalRequest { [CmdletBinding()] param ($InputObject, $Comment) }
        function script:Invoke-CMWmiQuery { [CmdletBinding()] param ($Query) }
        function script:Invoke-CMWmiMethod { [CmdletBinding()] param ($ClassName, $MethodName, $Parameter) }

        function script:New-TestApplication {
            param ([string]$Id = 'ScopeId_A/Application_B', [string]$InstallState = 'NotInstalled', [string[]]$Allowed = @('Install'), [bool]$Machine = $false, [int]$EvaluationState = 3)
            [pscustomobject]@{
                Id = $Id; Revision = '2'; IsMachineTarget = $Machine; Name = 'Test App'; Publisher = 'P'; SoftwareVersion = '1'; InstallState = $InstallState
                EvaluationState = $EvaluationState; ErrorCode = 0; PercentComplete = 0; AllowedActions = $Allowed; InProgressActions = @(); LastEvalTime = $null
            }
        }
        # Runs the user script with a request, with the registry mocked, and returns the last result.
        function script:Invoke-TestUserScript {
            param ([string]$Operation, [string[]]$Id = @(), [bool]$DryRun = $false)
            $strJson = ConvertTo-Json -Compress -InputObject @{ RunId = 'abc'; Operation = $Operation; DryRun = $DryRun; ApplicationId = [object[]]$Id; WaitSecond = 0 }
            $script:listWritten = New-Object -TypeName 'System.Collections.Generic.List[string]'
            & $script:scriptBlockUserSession ([System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($strJson)))
            $script:listWritten[$script:listWritten.Count - 1] | ConvertFrom-Json
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Guards of the file' {
    It 'calls a client method only in the script that runs as the user' {
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrCall = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-CimMethod' }, $true))
        # One call of CCM_Application, two reads of the process owner.
        $arrCall.Count | Should -Be 3
        @($arrCall | Where-Object { $_.Extent.Text -notmatch "'GetOwner(Sid)?'|-MethodName \`$strOperation" }) | Should -BeNullOrEmpty
    }

    It 'keeps the encoded command of the task under the length limit of a command line' {
        InModuleScope DeviceInspectorCommon {
            $strBody = ($script:scriptBlockUserSession.ToString() -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) -join "`n"
            [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($strBody)).Length | Should -BeLessThan 28000
            $arrError = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($strBody, [ref]$null, [ref]$arrError)
            @($arrError).Count | Should -Be 0
        }
    }

    It 'refuses <Value> as <Parameter>' -ForEach @(
        @{ Parameter = 'UserName'; Value = 'CONTOSO\a''; calc' }
        @{ Parameter = 'UserName'; Value = 'nodomain' }
        @{ Parameter = 'ApplicationId'; Value = 'a b' }
        @{ Parameter = 'ComputerName'; Value = 'WS01;x' }
    ) {
        $hashtableArgument = @{ ComputerName = 'WS01'; Operation = 'Install'; ApplicationId = 'ScopeId_A/Application_B'; DryRun = $true }
        $hashtableArgument[$Parameter] = $Value
        { Invoke-DeviceInspectorUserApplicationAction @hashtableArgument } | Should -Throw
    }
}

Describe 'Script of the user session' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Get-ChildItem { }
            Mock New-Item { }
            Mock Start-Sleep { }
            Mock Set-ItemProperty { if ($Name -eq 'Result') { $script:listWritten.Add($Value) } }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
            Mock Get-CimInstance { New-TestApplication; New-TestApplication -Id 'machine' -Machine $true }
        }
    }

    It 'lists only the applications of the user and calls no method' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Invoke-TestUserScript -Operation List
            $objResult.Succeeded | Should -BeTrue
            @($objResult.Items).Count | Should -Be 1
            @($objResult.Items)[0].AllowedActions | Should -Be @('Install')
            Should -Invoke Invoke-CimMethod -Times 0
        }
    }

    It 'calls no method in a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Invoke-TestUserScript -Operation Install -Id 'ScopeId_A/Application_B' -DryRun $true
            $objResult.Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 0
        }
    }

    It 'refuses a device-targeted application and an action that is not allowed' {
        InModuleScope DeviceInspectorCommon {
            (Invoke-TestUserScript -Operation Install -Id 'machine').Succeeded | Should -BeFalse
            (Invoke-TestUserScript -Operation Uninstall -Id 'ScopeId_A/Application_B').Succeeded | Should -BeFalse
            Should -Invoke Invoke-CimMethod -Times 0
        }
    }

    It 'installs with IsMachineTarget false and reports the outcome' {
        InModuleScope DeviceInspectorCommon {
            $script:intRead = 0
            Mock Get-CimInstance {
                $script:intRead++
                if ($script:intRead -eq 1) {
                    New-TestApplication
                } else {
                    New-TestApplication -InstallState 'Installed'
                }
            }
            $objResult = Invoke-TestUserScript -Operation Install -Id 'ScopeId_A/Application_B'
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -Be 'Install: 1 of 1 finished.'
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'Install' -and $Arguments.IsMachineTarget -eq $false -and $Arguments.IsRebootIfNeeded -eq $false }
        }
    }

    It 'reports a refused request' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
            $objResult = Invoke-TestUserScript -Operation Install -Id 'ScopeId_A/Application_B'
            $objResult.Succeeded | Should -BeFalse
            @($objResult.Steps) -join ' ' | Should -Match 'returned 5'
        }
    }
}

Describe 'Run as the signed-in user' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            function script:New-TestProcess {
                param ([int]$SessionId)
                New-CimInstance -ClientOnly -ClassName 'Win32_Process' -Property @{ SessionId = [uint32]$SessionId }
            }
            Mock Get-CimInstance { New-TestProcess -SessionId 2 } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Invoke-CimMethod { [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-1001' } } -ParameterFilter { $MethodName -eq 'GetOwnerSid' }
            Mock Invoke-CimMethod { [pscustomobject]@{ Domain = 'CONTOSO'; User = 'user1' } } -ParameterFilter { $MethodName -eq 'GetOwner' }
            Mock Register-ScheduledTask { }
            Mock Start-ScheduledTask { }
            Mock Unregister-ScheduledTask { }
            Mock Remove-Item { }
            Mock Start-Sleep { }
            Mock Get-ItemProperty { [pscustomobject]@{ Result = '{"Succeeded":true,"Summary":"ok","Steps":["s"],"Detail":[],"Items":[]}'; Done = 1 } }

            function script:Invoke-TestAsUser {
                param ([string]$UserName = '')
                # The New-ScheduledTask cmdlets only build objects in memory, so they are not mocked.
                & $script:scriptBlockChangeAsUser $false 'Install' @('a') $UserName 0 $script:scriptBlockUserSession.ToString() $script:scriptBlockReadSignedInUser.ToString()
            }
        }
    }

    It 'refuses when no user is signed in, and registers no task' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            $objResult = Invoke-TestAsUser
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Match 'No user is signed in'
            Should -Invoke Register-ScheduledTask -Times 0
        }
    }

    It 'refuses a user who is not signed in' {
        InModuleScope DeviceInspectorCommon {
            (Invoke-TestAsUser -UserName 'CONTOSO\other').Summary | Should -Match 'CONTOSO\\other is not signed in'
            Should -Invoke Register-ScheduledTask -Times 0
        }
    }

    It 'refuses to choose between two users' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestProcess -SessionId 2; New-TestProcess -SessionId 3 } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Invoke-CimMethod { [pscustomobject]@{ Sid = 'S-1-5-21-1-2-3-100{0}' -f $InputObject.CimInstanceProperties['SessionId'].Value } } -ParameterFilter { $MethodName -eq 'GetOwnerSid' }
            Mock Invoke-CimMethod { [pscustomobject]@{ Domain = 'CONTOSO'; User = 'user{0}' -f $InputObject.CimInstanceProperties['SessionId'].Value } } -ParameterFilter { $MethodName -eq 'GetOwner' }
            (Invoke-TestAsUser).Summary | Should -Match 'More than one user'
            Should -Invoke Register-ScheduledTask -Times 0
        }
    }

    It 'returns the result of the user and removes the task and the key' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Invoke-TestAsUser
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -Be 'ok'
            Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
            Should -Invoke Remove-Item -Times 1 -Exactly -ParameterFilter { $Path -like 'Registry::HKEY_USERS\S-1-5-21-1-2-3-1001\Software\DeviceInspector\UserRun\*' }
        }
    }

    It 'starts 10 applications with real ID lengths within the command line limit' {
        InModuleScope DeviceInspectorCommon {
            Mock Register-ScheduledTask { $script:intTestLength = $Action.Execute.Length + $Action.Arguments.Length + 3 }
            $arrId = [string[]]@(1..10 | ForEach-Object { 'ScopeId_{0}/Application_{0}' -f [guid]::NewGuid() })
            $objResult = & $script:scriptBlockChangeAsUser $false 'Uninstall' $arrId '' 0 $script:scriptBlockUserSession.ToString() $script:scriptBlockReadSignedInUser.ToString()
            $objResult.Succeeded | Should -BeTrue
            $script:intTestLength | Should -BeLessThan 32767
        }
    }

    It 'refuses a request that is too long for a command line, and registers no task' {
        InModuleScope DeviceInspectorCommon {
            $arrId = [string[]]@(1..10 | ForEach-Object { 'a' * 200 })
            $objResult = & $script:scriptBlockChangeAsUser $false 'Install' $arrId '' 0 $script:scriptBlockUserSession.ToString() $script:scriptBlockReadSignedInUser.ToString()
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*too long*'
            Should -Invoke Register-ScheduledTask -Times 0
        }
    }

    It 'removes the task when the start fails' {
        InModuleScope DeviceInspectorCommon {
            Mock Start-ScheduledTask { throw 'no session' }
            $objResult = Invoke-TestAsUser
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Match 'No result came'
            Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
        }
    }
}

Describe 'Public functions' {
    It 'passes a dry run to the device and returns an action record' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @(); Detail = @() } }
            $objResult = Invoke-DeviceInspectorUserApplicationAction -ComputerName 'WS01' -Operation Install -ApplicationId 'ScopeId_A/Application_B' -DryRun
            $objResult.Mode | Should -Be 'DRY RUN'
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq 'Install' }
        }
    }

    It 'takes 10 applications at most' {
        InModuleScope DeviceInspectorCommon {
            { Invoke-DeviceInspectorUserApplicationAction -ComputerName 'WS01' -Operation Install -ApplicationId ([string[]](1..11)) -DryRun } | Should -Throw
        }
    }

    It 'lists items with an error code that is not a number or not there' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @(); Detail = @(); UserName = 'CONTOSO\user1'; Items = @([pscustomobject]@{ Id = 'a'; ErrorCode = 'forged' }, [pscustomobject]@{ Id = 'b' }, [pscustomobject]@{ Id = 'c'; ErrorCode = -1 }) } }
            $objResult = Get-DeviceInspectorUserApplication -ComputerName 'WS01'
            $objResult.Problems.Count | Should -Be 0
            $objResult.Items.Count | Should -Be 3
        }
    }

    It 'lists with a problem text when the device does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { throw 'WinRM cannot complete.' }
            $objResult = Get-DeviceInspectorUserApplication -ComputerName 'WS01'
            $objResult.Items.Count | Should -Be 0
            $objResult.Problems | Should -Be @('Cannot read WS01. The log file has the reason.')
        }
    }
}

Describe 'Application request on the site' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Get-DeviceInspectorSignedInUser { [pscustomobject]@{ UserName = 'CONTOSO\user1' } }
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
            Mock Disconnect-InspectorSite { }
            Mock Get-CMDevice { [pscustomobject]@{ SMSID = 'GUID:1' } }
            Mock Get-CMApplication { [pscustomobject]@{ LocalizedDisplayName = 'Test App' } }
            Mock Get-CMApplicationDeployment { [pscustomobject]@{ OfferTypeID = 2; TargetCollectionID = 'XYZ00001' } }
            Mock Invoke-CMWmiQuery { [pscustomobject]@{ ResourceID = 1 } }
            Mock Get-DeviceInspectorUserApplication { [pscustomobject]@{ Items = @(); Problems = @(); ProblemDetail = @() } }
            Mock Get-CMApprovalRequest { }
            Mock Invoke-CMWmiMethod { [pscustomobject]@{ ReturnValue = 0 } }
            Mock Deny-CMApprovalRequest { }

            function script:Invoke-TestApproval {
                param ([string]$Operation = 'Approve', [string]$UserName = 'CONTOSO\user1', [switch]$DryRun)
                Invoke-DeviceInspectorUserApplicationRequest -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -Operation $Operation -UserName $UserName -DryRun:$DryRun -ModelName 'ScopeId_00000000-0000-0000-0000-000000000000/Application_00000000-0000-0000-0000-000000000000'
            }
        }
    }

    It 'creates the request with the client ID and the model name' {
        InModuleScope DeviceInspectorCommon {
            (Invoke-TestApproval).Succeeded | Should -BeTrue
            Should -Invoke Invoke-CMWmiMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'CreateApprovedRequest' -and $Parameter.ClientGUID -eq 'GUID:1' -and $Parameter.Username -eq 'CONTOSO\user1' }
        }
    }

    It 'changes nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            (Invoke-TestApproval -DryRun).Succeeded | Should -BeTrue
            Should -Invoke Invoke-CMWmiMethod -Times 0
        }
    }

    It 'refuses when <Case>' -ForEach @(
        @{ Case = 'the user is not signed in' }
        @{ Case = 'no deployment is available' }
        @{ Case = 'the user is not a member of the collection' }
        @{ Case = 'a request exists' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Case = $Case } {
            $strUser = 'CONTOSO\user1'
            if ($Case -like 'the user*') { $strUser = 'CONTOSO\other' }
            if ($Case -like 'no deployment*') { Mock Get-CMApplicationDeployment { [pscustomobject]@{ OfferTypeID = 0; TargetCollectionID = 'XYZ00001' } } }
            if ($Case -like '*not a member*') { Mock Invoke-CMWmiQuery { } }
            if ($Case -like 'a request*') { Mock Get-CMApprovalRequest { [pscustomobject]@{ RequestedMachine = 'WS01' } } }
            (Invoke-TestApproval -UserName $strUser).Succeeded | Should -BeFalse
            Should -Invoke Invoke-CMWmiMethod -Times 0
        }
    }

    It 'denies exactly one request' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMApprovalRequest { [pscustomobject]@{ RequestedMachine = 'WS01' }; [pscustomobject]@{ RequestedMachine = 'WS02' } }
            (Invoke-TestApproval -Operation Deny).Succeeded | Should -BeTrue
            Should -Invoke Deny-CMApprovalRequest -Times 1 -Exactly
        }
    }

    It 'keeps the request while the application is installed' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMApprovalRequest { [pscustomobject]@{ RequestedMachine = 'WS01' } }
            Mock Get-DeviceInspectorUserApplication { [pscustomobject]@{ Items = @([pscustomobject]@{ Id = 'ScopeId_00000000-0000-0000-0000-000000000000/Application_00000000-0000-0000-0000-000000000000'; InstallState = 'Installed' }); Problems = @(); ProblemDetail = @() } }
            (Invoke-TestApproval -Operation Deny).Summary | Should -Match 'Uninstall it first'
            Should -Invoke Deny-CMApprovalRequest -Times 0
        }
    }

    It 'keeps the request when the applications of the user cannot be read' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-DeviceInspectorUserApplication { [pscustomobject]@{ Items = @(); Problems = @('not signed in'); ProblemDetail = @() } }
            (Invoke-TestApproval -Operation Deny).Succeeded | Should -BeFalse
            Should -Invoke Deny-CMApprovalRequest -Times 0
        }
    }

    It 'keeps the raw reason in Detail only' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CMWmiMethod { throw 'provider says no' }
            $objResult = Invoke-TestApproval
            $objResult.Succeeded | Should -BeFalse
            $objResult.Detail | Should -Be @('provider says no')
            $objResult.Summary | Should -Not -Match 'provider says'
        }
    }
}

Describe 'Applications that the site can approve for a user' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
            Mock Disconnect-InspectorSite { }
            Mock Get-CMApplicationDeployment {
                [pscustomobject]@{ ApplicationName = 'Available App'; OfferTypeID = 2; TargetCollectionID = 'XYZ00001' }
                [pscustomobject]@{ ApplicationName = 'Listed App'; OfferTypeID = 2; TargetCollectionID = 'XYZ00001' }
                [pscustomobject]@{ ApplicationName = 'Required App'; OfferTypeID = 0; TargetCollectionID = 'XYZ00001' }
                [pscustomobject]@{ ApplicationName = 'Other Users App'; OfferTypeID = 2; TargetCollectionID = 'XYZ00002' }
            }
            Mock Invoke-CMWmiQuery { if ($Query -like "*'XYZ00001'*") { [pscustomobject]@{ ResourceID = 1 } } }
            Mock Get-CMApplication { [pscustomobject]@{ ModelName = "model of $Name"; LocalizedDisplayName = $Name; SoftwareVersion = '1'; IsExpired = $false } }
        }
    }

    It 'gives the applications with an available deployment to the user that the client does not list' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorUserApplicationCandidate -SiteServer 'sms01' -SiteCode 'XYZ' -UserName 'CONTOSO\user1' -ExcludeModelName 'model of Listed App'
            @($objResult.Items).Count | Should -Be 1
            $objResult.Items[0].ModelName | Should -Be 'model of Available App'
            @($objResult.Problems).Count | Should -Be 0
            Should -Invoke Invoke-CMWmiQuery -Times 2 -Exactly
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'leaves out a retired application' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMApplication { [pscustomobject]@{ ModelName = 'm'; LocalizedDisplayName = $Name; SoftwareVersion = '1'; IsExpired = $true } }
            @((Get-DeviceInspectorUserApplicationCandidate -SiteServer 'sms01' -SiteCode 'XYZ' -UserName 'CONTOSO\user1').Items).Count | Should -Be 0
        }
    }

    It 'gives a problem, not an error, when the site does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMApplicationDeployment { throw 'secret-boom' }
            $objResult = Get-DeviceInspectorUserApplicationCandidate -SiteServer 'sms01' -SiteCode 'XYZ' -UserName 'CONTOSO\user1'
            $objResult.Problems[0] | Should -Be 'The applications of the site cannot be read.'
            @($objResult.ProblemDetail)[0] | Should -Match 'secret-boom'
        }
    }
}
