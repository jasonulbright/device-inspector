#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Resource record (Module\DeviceInspector.P15.ResourceExplorer.ps1). The file is
# dot-sourced into the module. No test reaches a site: the connection functions and
# Get-CMDevice are replaced.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P15.ResourceExplorer.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    . (Get-Module -Name DeviceInspectorCommon) { . $args[0] } $script:strFile
    InModuleScope DeviceInspectorCommon {
        function script:Get-CMDevice {
            [CmdletBinding()]
            param ($Name, [switch]$Fast, [switch]$DisableWildcardHandling, $ResourceId, [switch]$Resource)
        }
        function script:New-TestDevice {
            param ([int]$Id = 100)
            [pscustomobject]@{
                ResourceID = $Id; Name = 'WS01'; SiteCode = 'XYZ'; Domain = 'EXAMPLE'; ClientType = 1
                ClientVersion = '5.00.9999.1000'; IsActive = $true; IsApproved = 1
                LastActiveTime = [datetime]::new(2026, 1, 2, 3, 4, 5); LastClientCheckTime = $null
                LastPolicyRequest = [datetime]::new(2026, 1, 2, 4, 0, 0)
            }
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Resource record' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestDevice = @(New-TestDevice)
            Mock Test-DeviceInspectorConsole { [pscustomobject]@{ Available = $true; Path = 'x'; Message = '' } }
            Mock Connect-InspectorSite { [pscustomobject]@{ SiteCode = 'XYZ' } }
            Mock Disconnect-InspectorSite { }
            Mock Get-CMDevice {
                if ($Resource) { [pscustomobject]@{ AgentName = @('MP_ClientRegistration', 'Heartbeat Discovery', 'Heartbeat Discovery') } } else { $script:arrTestDevice }
            }
        }
    }

    It 'calls only Get-CMDevice on the site' {
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        $arrSite = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -like '*-CM*' } | Select-Object -Unique)
        $arrSite | Should -Be @('Get-CMDevice')
    }

    It 'returns every field of the record' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01.example.com' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objResult.State | Should -Be 'Found'
            $objResult.ComputerName | Should -Be 'WS01'
            $objResult.Provider | Should -Be 'SMS Provider: sms01 / XYZ'
            $objResult.Problems.Count | Should -Be 0
            $objRow = $objResult.Items[0]
            $objRow.ResourceId | Should -Be 100
            $objRow.ClientType | Should -Be 'Computer'
            $objRow.AgentName | Should -Be 'MP_ClientRegistration, Heartbeat Discovery'
            $objRow.AgentVersion | Should -Be '5.00.9999.1000'
            $objRow.Active | Should -BeTrue
            $objRow.Approved | Should -Be 'Approved'
            $objRow.LastCheckIn | Should -Be '2026-01-02T03:04:05Z'
            $objRow.LastClientCheck | Should -BeNullOrEmpty
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'returns every record that has the name' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestDevice = @((New-TestDevice -Id 100), (New-TestDevice -Id 101))
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objResult.Items.Count | Should -Be 2
            $objResult.Problems | Should -Be @('2 resource records share the name WS01.')
        }
    }

    It 'says that the device is not in the site' {
        InModuleScope DeviceInspectorCommon {
            $script:arrTestDevice = @()
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objResult.State | Should -Be 'NotFound'
            $objResult.Items.Count | Should -Be 0
            $objResult.Problems | Should -Be @('No device named WS01 exists in site XYZ.')
        }
    }

    It 'says that no site is set and does not connect' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01'
            $objResult.State | Should -Be 'SiteMissing'
            $objResult.Provider | Should -Be 'SMS Provider: (not set) / (not set)'
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }

    It 'says that the console is missing' {
        InModuleScope DeviceInspectorCommon {
            Mock Test-DeviceInspectorConsole { [pscustomobject]@{ Available = $false; Path = ''; Message = 'No console.' } }
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objResult.State | Should -Be 'ConsoleMissing'
            $objResult.Problems | Should -Be @('No console.')
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }

    It 'keeps the raw text of a site failure out of Problems' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CMDevice { throw 'provider exploded' }
            $objResult = Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
            $objResult.State | Should -Be 'Failed'
            $objResult.Problems | Should -Be @('The device data of the site cannot be read. The log file has the reason.')
            $objResult.ProblemDetail | Should -Be @('provider exploded')
            Should -Invoke Disconnect-InspectorSite -Times 1 -Exactly
        }
    }

    It 'refuses a name that is not expected, before it connects' {
        InModuleScope DeviceInspectorCommon {
            { Get-DeviceInspectorResourceRecord -ComputerName 'WS*' -SiteServer 'sms01' -SiteCode 'XYZ' } | Should -Throw
            { Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XY' } | Should -Throw
            Should -Invoke Connect-InspectorSite -Times 0 -Exactly
        }
    }
}
