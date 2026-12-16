#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# The rows and texts that the window pages of services, health, processes, baselines, device facts and
# deployments show (Module\DeviceInspectorPageRows.ps1). No connection and no window.
param ()

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
}

Describe 'Hardware rows (device facts page)' {
    BeforeAll {
        $script:Fact = [pscustomobject]@{
            Computer        = [pscustomobject]@{ HostName = 'CLIENT01'; Domain = 'contoso.com'; PartOfDomain = $true; Manufacturer = 'M'; Model = 'V'; TotalMemoryBytes = 8589934592; Processor = 'P'; ProcessorCount = 1; CoreCount = 2; LogicalCoreCount = 4; SignedInUser = $null }
            Bios            = [pscustomobject]@{ Manufacturer = 'B'; Version = '1'; ReleaseDate = '2026-01-02'; SerialNumber = 'S'; SecureBoot = $false }
            Volumes         = @([pscustomobject]@{ Drive = 'C:'; Label = 'OS'; FileSystem = 'NTFS'; SizeBytes = 1073741824; FreeBytes = $null })
            PhysicalDisks   = @([pscustomobject]@{ Name = 'Disk 0'; MediaType = 'SSD'; Health = 'Healthy'; SizeBytes = 1073741824 })
            BitLockerRead   = $false
            BitLocker       = @()
            NetworkAdapters = @([pscustomobject]@{ Name = 'Ethernet'; MacAddress = 'aa'; IPAddress = '192.168.50.100'; Gateway = 'g'; DnsServer = 'd'; DnsDomain = 'contoso.com'; Dhcp = $false; DhcpServer = '' })
        }
        $script:Row = @(ConvertTo-DeviceInspectorHardwareRow -Fact $script:Fact)
    }

    It 'gives the <Name> of <Group> as <Value>' -ForEach @(
        @{ Group = 'Computer'; Name = 'Host Name'; Value = 'CLIENT01' }
        @{ Group = 'Computer'; Name = 'Domain Joined'; Value = 'Yes' }
        @{ Group = 'Computer'; Name = 'Memory'; Value = '8.0 GB' }
        @{ Group = 'Computer'; Name = 'Signed-In User'; Value = '' }
        @{ Group = 'BIOS'; Name = 'Secure Boot'; Value = 'No' }
        @{ Group = 'Volume C:'; Name = 'Size'; Value = '1.0 GB' }
        @{ Group = 'Volume C:'; Name = 'Free Space'; Value = '' }
        @{ Group = 'BitLocker'; Name = 'State'; Value = 'Not read' }
        @{ Group = 'Ethernet'; Name = 'IP Address'; Value = '192.168.50.100' }
    ) {
        $found = @($script:Row | Where-Object { $_.Group -eq $Group -and $_.Name -eq $Name })
        $found.Count | Should -Be 1
        $found[0].Value | Should -BeExactly $Value
    }
}

Describe 'Client agent setting rows (device facts page)' {
    BeforeAll {
        $setting = [pscustomobject]@{ SiteCode = 'MCM'; AutoAssignment = $true; HttpPort = 80; HttpsPort = 443; DnsSuffix = $null; InternetManagementPoint = ''; ProxyManagementPoint = ''; ServerLocatorPoint = ''; ClientId = 'GUID:1'; LogPath = 'C:\Windows\CCM\Logs'; LogShare = '\\pc\admin$\CCM\Logs'; SetupPath = 'C:\Windows\ccmsetup'; SetupShare = '\\pc\admin$\ccmsetup'; CachePath = 'C:\Windows\ccmcache'; CacheShare = '\\pc\admin$\ccmcache' }
        $script:Setting = @(ConvertTo-DeviceInspectorAgentSettingRow -Setting $setting)
    }

    It 'names the change for exactly the settings that Set-DeviceInspectorAgentSetting takes' {
        $names = @($script:Setting | Where-Object ChangeName | ForEach-Object ChangeName | Sort-Object)
        $valid = (Get-Command Set-DeviceInspectorAgentSetting).Parameters['Name'].Attributes | Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }
        $names | Should -Be @($valid.ValidValues | Sort-Object)
    }

    It 'shows a value that was not read as Not read' {
        ($script:Setting | Where-Object Name -EQ 'DNS Suffix').Value | Should -Be 'Not read'
        ($script:Setting | Where-Object Name -EQ 'Automatic Site Assignment').Value | Should -Be 'Yes'
    }

    It 'gives a folder only for the log, setup and cache settings' {
        @($script:Setting | Where-Object Folder | ForEach-Object Name) | Should -Be @('Client Log Folder', 'ccmsetup Folder', 'Client Cache Folder')
    }
}

Describe 'Configuration item rows (baselines page)' {
    It 'indents nested items and joins the broken rules' {
        $report = [pscustomobject]@{ Items = @(
                [pscustomobject]@{ Name = 'Outer'; Type = 'Baseline'; Version = '1'; Compliance = 'Non-Compliant'; Severity = ''; Detected = $null; Depth = 0; Violations = @() }
                [pscustomobject]@{ Name = 'Inner'; Type = 'Item'; Version = '2'; Compliance = 'Non-Compliant'; Severity = 'Warning'; Detected = $true; Depth = 1
                    Violations = @(
                        [pscustomobject]@{ Rule = 'R1'; Expected = '1'; CurrentValue = '0'; DiscoveryFailure = '' }
                        [pscustomobject]@{ Rule = 'R2'; Expected = 'x'; CurrentValue = 'y'; DiscoveryFailure = 'not found' }) }) }
        $rows = @(ConvertTo-DeviceInspectorConfigItemRow -Report $report)
        $rows.Count | Should -Be 2
        $rows[0].Name | Should -BeExactly 'Outer'
        $rows[0].Detected | Should -Be ''
        $rows[1].Name | Should -BeExactly '  Inner'
        $rows[1].Detected | Should -Be 'Yes'
        $rows[1].Violations | Should -BeExactly 'R1: expected 1, found 0; R2: expected x, found y (not found)'
    }
}

Describe 'Detail texts' {
    It 'lists the dependencies of a service with their state' {
        $service = [pscustomobject]@{ Name = 'CcmExec'; DisplayName = 'SMS Agent Host'; PathName = 'C:\Windows\CCM\CcmExec.exe'; StartName = 'LocalSystem'; ProcessId = 10
            RequiredServices = @([pscustomobject]@{ Name = 'Winmgmt'; State = 'Running' }); DependentServices = @() }
        $text = ConvertTo-DeviceInspectorServiceDetailText -Service $service
        $text | Should -Match 'Needs: Winmgmt \(Running\)'
        $text | Should -Match 'Needed by: none'
        $text | Should -Match 'Path: C:\\Windows\\CCM\\CcmExec\.exe'
    }

    It 'lists the command line and the policy properties of a program, sorted by name' {
        $program = [pscustomobject]@{ CommandLine = 'setup.exe /quiet'; Type = 'Package'; Source = 'Machine policy'; Version = '1'; RepeatRunBehavior = 'RerunNever'; RestartRequired = $false; Expires = ''; Policy = @{ PRG_MaxExecTime = 120; ADV_RepeatRunBehavior = 'RerunNever' } }
        $lines = (ConvertTo-DeviceInspectorProgramDetailText -Program $program) -split "`r?`n"
        $lines[0] | Should -Be 'Command line: setup.exe /quiet'
        $lines[3] | Should -Be 'ADV_RepeatRunBehavior: RerunNever'
        $lines[4] | Should -Be 'PRG_MaxExecTime: 120'
    }

    It 'shows the path, the command line, the parent ID and the threads of a process' {
        $process = [pscustomobject]@{ Name = 'a.exe'; ParentProcessId = 7; ThreadCount = 3; ExecutablePath = 'C:\a.exe'; CommandLine = 'a.exe /x' }
        $lines = (ConvertTo-DeviceInspectorProcessDetailText -Process $process) -split "`r?`n"
        $lines | Should -Be @('a.exe    Parent ID: 7    Threads: 3', 'Path: C:\a.exe', 'Command line: a.exe /x')
    }

    It 'shows the values of a deployed application that the grid does not show, and leaves empty lines out' {
        $app = [pscustomobject]@{ Name = 'App'; Publisher = 'p'; Revision = '2'; ApplicabilityState = 'Applicable'; EvaluationState = 1; LastEvaluation = 't'; Description = ''; ErrorText = 'broken' }
        $lines = (ConvertTo-DeviceInspectorApplicationDetailText -Application $app) -split "`r?`n"
        $lines | Should -Be @('App', 'Publisher: p    Revision: 2    Applicability: Applicable', 'Evaluation state: 1    Last evaluation (UTC): t', 'broken')
    }

    It 'shows the registry key and the folders of an installed product' {
        $product = [pscustomobject]@{ Name = 'P'; View = '64-bit'; KeyName = 'k'; InstallLocation = 'C:\p'; InstallSource = 'C:\s' }
        $lines = (ConvertTo-DeviceInspectorProductDetailText -Product $product) -split "`r?`n"
        $lines | Should -Be @('P', 'View: 64-bit    Registry key: k', 'Install location: C:\p', 'Install source: C:\s')
    }
}

Describe 'Application action reasons (deployments page)' {
    It '<Case>' -ForEach @(
        @{ Case = 'blocks a user-targeted application'; Machine = $false; Allowed = @('Install'); Progress = @(); State = 0; Operation = 'Install'; Pattern = 'targeted at a user' }
        @{ Case = 'allows an action that the client allows'; Machine = $true; Allowed = @('Install'); Progress = @(); State = 0; Operation = 'Install'; Pattern = '^$' }
        @{ Case = 'blocks an action that the client does not allow'; Machine = $true; Allowed = @('Install'); Progress = @(); State = 0; Operation = 'Uninstall'; Pattern = 'does not allow Uninstall' }
        @{ Case = 'blocks cancel without a pending job'; Machine = $true; Allowed = @(); Progress = @(); State = 1; Operation = 'Cancel'; Pattern = 'no pending job' }
        @{ Case = 'allows cancel with a job in progress'; Machine = $true; Allowed = @(); Progress = @('Install'); State = 1; Operation = 'Cancel'; Pattern = '^$' }
        @{ Case = 'allows cancel while the state says pending'; Machine = $true; Allowed = @(); Progress = @(); State = 6; Operation = 'Cancel'; Pattern = '^$' }
    ) {
        $app = [pscustomobject]@{ Name = 'App'; IsMachineTarget = $Machine; AllowedActions = $Allowed; InProgressActions = $Progress; EvaluationState = $State }
        Get-DeviceInspectorApplicationActionBlock -Application $app -Operation $Operation | Should -Match $Pattern
    }
}
