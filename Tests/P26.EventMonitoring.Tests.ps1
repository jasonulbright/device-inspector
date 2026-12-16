#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device or a management point.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    # The module does not load the file yet, so load it into the module scope.
    . (Get-Module -Name DeviceInspectorCommon) { param($strPath) . $strPath } (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P26.EventMonitoring.ps1')

    function New-FakeWatch {
        [pscustomobject]@{ SourceIdentifier = 'P26.Test.{0}' -f [guid]::NewGuid().ToString('N'); CimSession = 'session'; IsActive = $true }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Client event watch' {
    It 'removes the session when the subscription fails' {
        Mock -ModuleName DeviceInspectorCommon New-EventWatchSession { 'session' }
        Mock -ModuleName DeviceInspectorCommon Register-EventWatchSubscription { throw 'denied' }
        Mock -ModuleName DeviceInspectorCommon Remove-CimSession { } -RemoveParameterType 'CimSession'
        { InModuleScope DeviceInspectorCommon { Start-DeviceInspectorClientEventWatch -ComputerName 'WS01' } } | Should -Throw 'denied'
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimSession -Times 1 -Exactly
    }

    It 'returns an active watch with the management point' {
        Mock -ModuleName DeviceInspectorCommon New-EventWatchSession { 'session' }
        Mock -ModuleName DeviceInspectorCommon Register-EventWatchSubscription { }
        Mock -ModuleName DeviceInspectorCommon Get-EventWatchManagementPoint { 'mp01.example.test' }
        $objWatch = InModuleScope DeviceInspectorCommon { Start-DeviceInspectorClientEventWatch -ComputerName 'WS01' }
        $objWatch.IsActive | Should -BeTrue
        $objWatch.ManagementPoint | Should -Be 'mp01.example.test'
        $objWatch.SourceIdentifier | Should -BeLike 'DeviceInspector.ClientEvent.*'
    }

    It 'returns each queued event once, oldest first, with the download source' {
        $objWatch = New-FakeWatch
        $intNext = 0
        $script:arrQueued = @(foreach ($strClass in 'CCM_PolicyAgent_PolicyDownloadStarted', 'CCM_PolicyAgent_AssignmentsRequested') {
                $objInstance = New-CimInstance -ClientOnly -ClassName $strClass -Property @{
                    DownloadSource = 'http://<mp>/SMS_MP/.sms_pol?{a}.1_00'; ResourceName = 'WS01'; TIME_CREATED = [uint64]5
                }
                $intNext++
                # The reader sorts by identifier, so the second class gets the lower one.
                [pscustomobject]@{ EventIdentifier = 3 - $intNext; TimeGenerated = Get-Date; SourceEventArgs = [pscustomobject]@{ NewEvent = $objInstance } }
            })
        Mock -ModuleName DeviceInspectorCommon Get-Event { $script:arrQueued }
        Mock -ModuleName DeviceInspectorCommon Remove-Event { }
        $arrEvent = @(InModuleScope DeviceInspectorCommon -Parameters @{ Watch = $objWatch } { param($Watch) Receive-DeviceInspectorClientEvent -Watch $Watch })
        $arrEvent.Count | Should -Be 2
        $arrEvent[0].IsPolicyDownloadStart | Should -BeFalse
        $arrEvent[1].IsPolicyDownloadStart | Should -BeTrue
        $arrEvent[1].DownloadSource | Should -BeLike 'http://<mp>/*'
        @($arrEvent[1].Properties.Name) | Should -Be @('DownloadSource', 'ResourceName')
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-Event -Times 2 -Exactly
    }

    It 'returns nothing when no event waits' {
        $objWatch = New-FakeWatch
        @(InModuleScope DeviceInspectorCommon -Parameters @{ Watch = $objWatch } { param($Watch) Receive-DeviceInspectorClientEvent -Watch $Watch }).Count | Should -Be 0
    }

    It 'stops once' {
        Mock -ModuleName DeviceInspectorCommon Unregister-Event { }
        Mock -ModuleName DeviceInspectorCommon Remove-CimSession { } -RemoveParameterType 'CimSession'
        $objWatch = New-FakeWatch
        InModuleScope DeviceInspectorCommon -Parameters @{ Watch = $objWatch } {
            param($Watch)
            Stop-DeviceInspectorClientEventWatch -Watch $Watch
            Stop-DeviceInspectorClientEventWatch -Watch $Watch
        }
        $objWatch.IsActive | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Unregister-Event -Times 1 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimSession -Times 1 -Exactly
    }

    It 'writes an event as text' {
        InModuleScope DeviceInspectorCommon {
            $objEvent = [pscustomobject]@{ Time = [datetime]'2026-01-02 03:04:05'; ClassName = 'CCM_Test'; Properties = @([pscustomobject]@{ Name = 'A'; Value = '1' }) }
            ConvertTo-DeviceInspectorClientEventText -ClientEvent $objEvent | Should -Be ('2026-01-02 03:04:05 CCM_Test' + [Environment]::NewLine + '    A: 1')
        }
    }
}

Describe 'Get-DeviceInspectorPolicyBody' {
    BeforeAll {
        function Get-Body {
            param([string]$Source)
            InModuleScope DeviceInspectorCommon -Parameters @{ Source = $Source } {
                param($Source)
                Get-DeviceInspectorPolicyBody -DownloadSource $Source -ManagementPoint 'mp01.example.test'
            }
        }
    }

    It 'requests nothing for <Source>' -ForEach @(
        @{ Source = 'http://other.example.test/SMS_MP/.sms_pol?{a}.1_00' }
        @{ Source = 'http://<mp>/SMS_MP/.sms_aut?x' }
        @{ Source = 'http://user@<mp>/SMS_MP/.sms_pol?a' }
        @{ Source = 'file://<mp>/SMS_MP/.sms_pol?a' }
        @{ Source = 'http://<mp>@evil.example.test/SMS_MP/.sms_pol?a' }
        @{ Source = '' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest { }
        (Get-Body $Source).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest -Times 0 -Exactly
    }

    It 'puts the management point in place and indents the XML' {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest {
            $arrByte = [byte[]](@(0xFF, 0xFE) + [System.Text.Encoding]::Unicode.GetBytes("<Policy><A>1</A></Policy>`0"))
            , $arrByte
        }
        $objResult = Get-Body 'http://<mp>/SMS_MP/.sms_pol?{a}.1_00'
        $objResult.Succeeded | Should -BeTrue
        $objResult.Uri | Should -Be 'http://mp01.example.test/SMS_MP/.sms_pol?{a}.1_00'
        $objResult.Xml | Should -Match '\r?\n  <A>1</A>'
    }

    It 'unpacks a zlib body' {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest {
            $objMemory = New-Object -TypeName 'System.IO.MemoryStream'
            $objDeflate = New-Object -TypeName 'System.IO.Compression.DeflateStream' -ArgumentList $objMemory, ([System.IO.Compression.CompressionMode]::Compress), $true
            $arrInner = [System.Text.Encoding]::Unicode.GetBytes('<Policy>ok</Policy>')
            $objDeflate.Write($arrInner, 0, $arrInner.Length)
            $objDeflate.Close()
            $strHex = '789C' + (($objMemory.ToArray() | ForEach-Object { $_.ToString('X2') }) -join '')
            , [System.Text.Encoding]::UTF8.GetBytes(('<PolicyXML Compression="zlib">{0}</PolicyXML>' -f $strHex))
        }
        (Get-Body 'http://<mp>/SMS_MP/.sms_pol?a').Xml | Should -Be '<Policy>ok</Policy>'
    }

    It 'fails on <Name>' -ForEach @(
        @{ Name = 'the error page of a refused policy'; Body = '<HTML><HEAD><TITLE>ERROR</TITLE></HEAD><BODY></BODY></HTML>' }
        @{ Name = 'XML that is not a policy'; Body = '<Other/>' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest { , [System.Text.Encoding]::UTF8.GetBytes($Body) }
        $objResult = Get-Body 'http://<mp>/SMS_MP/.sms_pol?a'
        $objResult.Succeeded | Should -BeFalse
        $objResult.Xml | Should -Be ''
    }

    It 'refuses a document type' {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest { , [System.Text.Encoding]::UTF8.GetBytes('<!DOCTYPE a [<!ENTITY b "c">]><a>&b;</a>') }
        (Get-Body 'http://<mp>/SMS_MP/.sms_pol?a').Succeeded | Should -BeFalse
    }

    It 'returns the reason of a failed request' {
        Mock -ModuleName DeviceInspectorCommon Invoke-PolicyBodyRequest { throw 'refused' }
        $objResult = Get-Body 'http://<mp>/SMS_MP/.sms_pol?a'
        $objResult.Succeeded | Should -BeFalse
        @($objResult.Detail) | Should -Be @('refused')
    }
}
