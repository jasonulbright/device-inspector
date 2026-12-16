#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Status messages (Module\DeviceInspector.P16.StatusMessages.ps1). The file is dot-sourced
# into the module. No test reaches a site: the site drive and the query are mocked.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    InModuleScope DeviceInspectorCommon {
        function script:New-TestMessage {
            param ([long]$RecordId = 100, [uint32]$Severity = 1073741824, [string]$Component = 'Software Distribution')
            [pscustomobject]@{
                Time = [datetime]'2026-01-02T03:04:05'; Severity = $Severity; MachineName = 'WS01'; Component = $Component
                MessageID = [uint32]10008; RecordID = $RecordId; ModuleName = 'SMS Client'; SiteCode = 'XYZ'
            }
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Status message list' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:listTestQuery = New-Object -TypeName 'System.Collections.Generic.List[string]'
            $script:arrTestRow = @(New-TestMessage)
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
            Mock Disconnect-InspectorSite { }
            Mock Invoke-SiteQuery { $script:listTestQuery.Add($Query); $script:arrTestRow }
        }
    }

    It 'returns grid rows with UTC time and the severity name' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestRow = @((New-TestMessage -RecordId 1), (New-TestMessage -RecordId 2 -Severity 2147483648), (New-TestMessage -RecordId 3 -Severity 3221225472))
            $objResult = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01'
            $objResult.Count | Should -Be 3
            $objResult.Truncated | Should -BeFalse
            $objResult.Items[0].Time | Should -Be '2026-01-02T03:04:05Z'
            $objResult.Items.Severity | Should -Be @('Information', 'Warning', 'Error')
            $objResult.Items[0].RecordId | Should -Be 1
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'matches the short and the full name, and escapes the LIKE wildcard' {
        InModuleScope DeviceInspectorCommon {
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS_01'
            $script:listTestQuery[0] | Should -BeLike "*(MachineName = 'WS_01' OR MachineName LIKE 'WS``[_``]01.%')*"
            $script:listTestQuery[0] | Should -Match 'ORDER BY Time DESC$'
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01' -ExactMachineName
            $script:listTestQuery[1] | Should -Not -BeLike '*LIKE*'
        }
    }

    It 'matches the short name too for a full name, but not for an IP address' {
        InModuleScope DeviceInspectorCommon {
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01.contoso.com'
            $script:listTestQuery[0] | Should -BeLike "*(MachineName = 'WS01.contoso.com' OR MachineName = 'WS01')*"
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName '192.168.50.100'
            $script:listTestQuery[1] | Should -Not -BeLike '* OR *'
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01.contoso.com' -ExactMachineName
            $script:listTestQuery[2] | Should -Not -BeLike '* OR *'
        }
    }

    It 'puts the time window, severity and component into the query' {
        InModuleScope DeviceInspectorCommon {
            $datetimeBefore = [datetime]::UtcNow.AddHours(-4).AddSeconds(-2)
            $null = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01' -Hours 4 -Severity Error -Component 'Software Distribution'
            $strQuery = $script:listTestQuery[0]
            $strQuery | Should -BeLike "*Severity = -1073741824*"
            $strQuery | Should -BeLike "*Component = 'Software Distribution'*"
            $strQuery -match "Time >= '(\d{14})\.000000\+000'" | Should -BeTrue
            [datetime]::ParseExact($Matches[1], 'yyyyMMddHHmmss', [cultureinfo]::InvariantCulture) | Should -BeGreaterThan $datetimeBefore
        }
    }

    It 'says when the record limit cuts the result' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestRow = @(1..5 | ForEach-Object { New-TestMessage -RecordId $_ })
            $objResult = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01' -Maximum 3
            $objResult.Count | Should -Be 3
            $objResult.Truncated | Should -BeTrue
            $objResult.Summary | Should -BeLike '*site has more*'
        }
    }

    It 'stops when the token is cancelled' {
        InModuleScope DeviceInspectorCommon {
            $objSource = New-Object -TypeName 'System.Threading.CancellationTokenSource'
            $script:objTestSource = $objSource
            Mock Invoke-SiteQuery { New-TestMessage; $script:objTestSource.Cancel(); New-TestMessage -RecordId 2 }
            $objResult = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01' -CancellationToken $objSource.Token
            $objResult.Cancelled | Should -BeTrue
            $objResult.Count | Should -Be 0
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'gives a fixed problem text and keeps the raw text apart' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-SiteQuery { throw 'Provider failure text.' }
            $objResult = Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01'
            $objResult.Problems[0] | Should -Not -BeLike '*Provider failure*'
            $objResult.ProblemDetail | Should -Be @('Provider failure text.')
        }
    }

    It 'refuses a value that could change the query: <Name>' -ForEach @(
        @{ Name = 'quote in name'; Splat = @{ ComputerName = "WS01' OR '1'='1" } }
        @{ Name = 'wildcard in name'; Splat = @{ ComputerName = 'WS%' } }
        @{ Name = 'line break'; Splat = @{ ComputerName = "WS01`n" } }
        @{ Name = 'quote in component'; Splat = @{ ComputerName = 'WS01'; Component = "a'b" } }
        @{ Name = 'backslash in component'; Splat = @{ ComputerName = 'WS01'; Component = 'a\' } }
        @{ Name = 'other window'; Splat = @{ ComputerName = 'WS01'; Hours = 5 } }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Splat = $Splat } {
            { Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' @Splat } | Should -Throw
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }
}

Describe 'Insertion strings and message text' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:listTestQuery = New-Object -TypeName 'System.Collections.Generic.List[string]'
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
            Mock Disconnect-InspectorSite { }
            Mock Get-StatusMessageTemplate { '%11Deployment "%1" from "%3" %2%12' }
            Mock Invoke-SiteQuery {
                $script:listTestQuery.Add($Query)
                if ($Query -like '*InsStrings*') {
                    [pscustomobject]@{ RecordID = 100; InsStrIndex = 2; InsStrValue = 'third %1' }
                    [pscustomobject]@{ RecordID = 100; InsStrIndex = 0; InsStrValue = 'XYZ20001' }
                } else {
                    [pscustomobject]@{ RecordID = 100; AttributeID = 401; AttributeValue = 'XYZ20001' }
                }
            }
        }
    }

    It 'keeps the positions, fills the text and names the attributes' {
        InModuleScope DeviceInspectorCommon {
            $objRow = [pscustomobject]@{ RecordId = 100; ModuleName = 'SMS Client'; MessageId = 10008; SeverityValue = [uint32]1073741824 }
            $objItem = (Get-DeviceInspectorStatusMessageDetail -SiteServer 'sms01' -SiteCode 'XYZ' -Message $objRow).Items[0]
            $objItem.InsertionStrings | Should -Be @('XYZ20001', '', 'third %1')
            $objItem.MessageText | Should -Be 'Deployment "XYZ20001" from "third %1"'
            $objItem.Attributes[0].Name | Should -Be 'Deployment ID'
            $objItem.DetailText | Should -BeLike '*Insertion string 3: third*'
            $script:listTestQuery[0] | Should -BeLike '*RecordID IN (100)'
        }
    }

    It 'asks in groups of fifty record IDs' {
        InModuleScope DeviceInspectorCommon {
            $arrRow = @(1..120 | ForEach-Object { [pscustomobject]@{ RecordId = $_; ModuleName = ''; MessageId = 1; SeverityValue = 0 } })
            $null = Get-DeviceInspectorStatusMessageDetail -SiteServer 'sms01' -SiteCode 'XYZ' -Message $arrRow
            $script:listTestQuery.Count | Should -Be 6
        }
    }

    It 'refuses a record ID that is not a number' {
        InModuleScope DeviceInspectorCommon {
            $objRow = [pscustomobject]@{ RecordId = '1) OR (1=1'; ModuleName = ''; MessageId = 1; SeverityValue = 0 }
            { Get-DeviceInspectorStatusMessageDetail -SiteServer 'sms01' -SiteCode 'XYZ' -Message $objRow } | Should -Throw
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }

    It 'removes the marks and leaves a missing insert empty' {
        InModuleScope DeviceInspectorCommon {
            Expand-StatusMessageTemplate -Template '%11a %1 b %9 c%12' -InsertionString @('x') | Should -Be 'a x b  c'
        }
    }
}

Describe 'Message files of the console' {
    It 'reads a client message when the console is here' -Skip:(-not $env:SMS_ADMIN_UI_PATH) {
        InModuleScope DeviceInspectorCommon {
            Get-StatusMessageTemplate -ModuleName 'SMS Client' -MessageId 10008 -Severity 1073741824 | Should -BeLike '*completed successfully*'
            Get-StatusMessageTemplate -ModuleName 'No such module' -MessageId 10008 -Severity 1073741824 | Should -Be ''
        }
    }
}
