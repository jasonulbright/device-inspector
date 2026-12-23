#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The extracted functions read the global preferences.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The extracted functions read these variables by scope.')]
param ()

# The grouped navigation pane (O-004, W-18): the groups of the module, the saved list of collapsed groups, the layout rule,
# the XAML structure and the wiring in the shell. The measured fit at 1920x1032 is in Density.Window.Tests.ps1.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    $script:Groups = @(Get-DeviceInspectorNavigationGroup)
    $script:XamlPath = Join-Path $script:AppRoot 'MainWindow.xaml'
    [xml]$script:Xaml = [System.IO.File]::ReadAllText($script:XamlPath)
    $script:XNs = 'http://schemas.microsoft.com/winfx/2006/xaml'
    $script:StartPath = Join-Path $script:AppRoot 'start-deviceinspector.ps1'
    $script:StartAst = [System.Management.Automation.Language.Parser]::ParseFile($script:StartPath, [ref]$null, [ref]$null)
    $script:ShellPath = Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1'
    $script:ShellAst = [System.Management.Automation.Language.Parser]::ParseFile($script:ShellPath, [ref]$null, [ref]$null)
    function Get-ElementName($Element) { $Element.GetAttribute('Name', $script:XNs) }
    # The view name and the x:Name of its sidebar button, from the window configuration of the tests.
    . "$PSScriptRoot\WindowConfig.ps1"
    $script:XamlViewButton = @{}
    foreach ($v in $script:AppConfig.Views) { $script:XamlViewButton[$v.Name] = $v.Button }
}

Describe 'The groups' {
    It 'has six groups with Title Case names, a key with no space and a tooltip' {
        $script:Groups.Count | Should -Be 6
        foreach ($g in $script:Groups) {
            $g.Name | Should -Match '^([A-Z][a-z]+)( [A-Z][a-z]+)*$' -Because $g.Name
            $g.Key | Should -Be ($g.Name -replace ' ', '')
            $g.Tooltip | Should -Match '^[\x20-\x7E]{1,160}$'
            $g.Tooltip | Should -Match '\.$'
        }
        @($script:Groups.Name | Select-Object -Unique).Count | Should -Be 6
    }

    It 'names the groups of Client Center and the console pages' {
        $script:Groups.Name | Should -Be @('Devices', 'Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools')
    }

    It 'holds every view except Home once, and the views are the sidebar buttons of the start script' {
        $names = @(foreach ($h in $script:StartAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$script:ViewButtons' }, $true)) {
                foreach ($hash in $h.Right.FindAll({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $true)) {
                    $pairs = @{}; foreach ($kv in $hash.KeyValuePairs) { $pairs[[string]$kv.Item1.Value] = $kv.Item2.Extent.Text }
                    if (-not $pairs.ContainsKey('IsGroup')) { $pairs['Name'].Trim("'") }
                }
            })
        $names.Count | Should -Be 34
        $inGroups = @($script:Groups | ForEach-Object { $_.View })
        $inGroups.Count | Should -Be 33
        @($inGroups | Select-Object -Unique).Count | Should -Be 33
        @($names | Where-Object { $_ -ne 'Home' } | Sort-Object) | Should -Be @($inGroups | Sort-Object)
        $inGroups | Should -Not -Contain 'Home'
    }

    It 'returns copies, so a caller cannot change the groups' {
        $first = @(Get-DeviceInspectorNavigationGroup)
        $first[0].Name = 'Changed'
        (@(Get-DeviceInspectorNavigationGroup))[0].Name | Should -Be 'Devices'
    }
}

Describe 'The saved list of collapsed groups' {
    It 'gives the default for <Case>: every group collapsed except Devices' -ForEach @(
        @{ Case = 'no key'; Settings = @{} }
        @{ Case = 'a null value'; Settings = @{ NavCollapsedGroups = $null } }
        @{ Case = 'a number'; Settings = @{ NavCollapsedGroups = 5 } }
        @{ Case = 'a boolean'; Settings = @{ NavCollapsedGroups = $true } }
        @{ Case = 'an object'; Settings = @{ NavCollapsedGroups = [pscustomobject]@{ A = 1 } } }
        @{ Case = 'a hashtable'; Settings = @{ NavCollapsedGroups = @{ Monitoring = $true } } }
        @{ Case = 'a list of numbers'; Settings = @{ NavCollapsedGroups = @(1, 2) } }
        @{ Case = 'names of no group'; Settings = @{ NavCollapsedGroups = @('Old Group', 'Other') } }
        @{ Case = 'an empty string'; Settings = @{ NavCollapsedGroups = '' } }
    ) {
        @(Get-DeviceInspectorNavigationCollapsed -Settings $Settings) | Should -Be @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools')
    }

    It 'gives the default for settings that are null' {
        @(Get-DeviceInspectorNavigationCollapsed -Settings $null).Count | Should -Be 5
    }

    It 'takes an empty list as: every group is expanded' {
        @(Get-DeviceInspectorNavigationCollapsed -Settings @{ NavCollapsedGroups = @() }).Count | Should -Be 0
    }

    It 'keeps the known names in the order of the screen, in the case of the group, once, and drops the others' {
        $saved = @('tools', 'MONITORING', 'Monitoring', 'Gone', ' Inventory ')
        @(Get-DeviceInspectorNavigationCollapsed -Settings @{ NavCollapsedGroups = $saved }) | Should -Be @('Inventory', 'Monitoring', 'Tools')
    }

    It 'takes one name as a string' {
        @(Get-DeviceInspectorNavigationCollapsed -Settings @{ NavCollapsedGroups = 'Client Agent' }) | Should -Be @('Client Agent')
    }

    It 'collapses and expands one group and returns the list' {
        $settings = @{ NavCollapsedGroups = @('Tools') }
        @(Set-DeviceInspectorNavigationCollapsed -Settings $settings -Name 'Monitoring' -Collapsed $true) | Should -Be @('Monitoring', 'Tools')
        @(Set-DeviceInspectorNavigationCollapsed -Settings $settings -Name 'Tools' -Collapsed $false) | Should -Be @('Monitoring')
        @($settings['NavCollapsedGroups']) | Should -Be @('Monitoring')
        $settings['NavCollapsedGroups'] | Should -BeOfType ([string])
        @(Set-DeviceInspectorNavigationCollapsed -Settings $settings -Name 'Monitoring' -Collapsed $false).Count | Should -Be 0
        $settings.ContainsKey('NavCollapsedGroups') | Should -BeTrue
        @($settings['NavCollapsedGroups']).Count | Should -Be 0
    }

    It 'starts from the default when the value is missing' {
        $settings = @{}
        @(Set-DeviceInspectorNavigationCollapsed -Settings $settings -Name 'Devices' -Collapsed $true).Count | Should -Be 6
        $settings2 = @{ NavCollapsedGroups = 'junk-value-123' }
        @(Set-DeviceInspectorNavigationCollapsed -Settings $settings2 -Name 'Monitoring' -Collapsed $false) | Should -Be @('Inventory', 'Software Distribution', 'Client Agent', 'Tools')
    }

    It 'refuses a name of no group' {
        { Set-DeviceInspectorNavigationCollapsed -Settings @{} -Name 'Nowhere' -Collapsed $true } | Should -Throw
    }

    It 'loads from a settings file: a missing key, a null, an empty list and a list' -ForEach @(
        @{ Json = '{}'; Expected = @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools') }
        @{ Json = '{ "NavCollapsedGroups": null }'; Expected = @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools') }
        @{ Json = '{ "NavCollapsedGroups": [] }'; Expected = @() }
        @{ Json = '{ "NavCollapsedGroups": ["Monitoring", "Tools"] }'; Expected = @('Monitoring', 'Tools') }
        @{ Json = '{ "NavCollapsedGroups": "Monitoring" }'; Expected = @('Monitoring') }
        @{ Json = '{ "NavCollapsedGroups": 7 }'; Expected = @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools') }
        @{ Json = '{ "PinnedPages": ["Logs"] }'; Expected = @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools') }
    ) {
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.json')
        [System.IO.File]::WriteAllText($path, $Json)
        $read = Read-SuiteSettings -Path $path -Defaults (Get-DeviceInspectorSettingDefault)
        $got = @(Get-DeviceInspectorNavigationCollapsed -Settings $read)
        $got.Count | Should -Be @($Expected).Count
        if (@($Expected).Count -gt 0) { $got | Should -Be $Expected }
    }

    It 'saves the list and reads it again' {
        $path = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.json')
        $settings = Read-SuiteSettings -Path $path -Defaults (Get-DeviceInspectorSettingDefault)
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $settings -Name 'Devices' -Collapsed $false
        Save-SuiteSettings -Path $path -Settings $settings | Should -BeTrue
        $again = Read-SuiteSettings -Path $path -Defaults (Get-DeviceInspectorSettingDefault)
        @(Get-DeviceInspectorNavigationCollapsed -Settings $again) | Should -Be @('Inventory', 'Software Distribution', 'Monitoring', 'Client Agent', 'Tools')
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $again -Name 'Tools' -Collapsed $false
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $again -Name 'Inventory' -Collapsed $false
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $again -Name 'Software Distribution' -Collapsed $false
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $again -Name 'Monitoring' -Collapsed $false
        $null = Set-DeviceInspectorNavigationCollapsed -Settings $again -Name 'Client Agent' -Collapsed $false
        Save-SuiteSettings -Path $path -Settings $again | Should -BeTrue
        $last = Read-SuiteSettings -Path $path -Defaults (Get-DeviceInspectorSettingDefault)
        @(Get-DeviceInspectorNavigationCollapsed -Settings $last).Count | Should -Be 0
    }

    It 'has a default in the settings, so that the key is read from a file' {
        (Get-DeviceInspectorSettingDefault).ContainsKey('NavCollapsedGroups') | Should -BeTrue
        (Get-DeviceInspectorSettingDefault)['NavCollapsedGroups'] | Should -BeNullOrEmpty
    }
}

Describe 'The layout' {
    It 'shows every view of an expanded group' {
        $layout = @(Get-DeviceInspectorNavigationLayout -Collapsed @() -ActiveView 'Home')
        $layout.Count | Should -Be 6
        foreach ($g in $layout) { $g.Expanded | Should -BeTrue; @($g.View | Where-Object { -not $_.Shown }).Count | Should -Be 0 }
    }

    It 'shows only the view on screen in a collapsed group, and nothing when the view is Home' {
        $layout = @(Get-DeviceInspectorNavigationLayout -Collapsed @('Monitoring', 'Tools') -ActiveView 'Logs')
        $monitoring = $layout | Where-Object Group -eq 'Monitoring'
        $monitoring.Expanded | Should -BeFalse
        @($monitoring.View | Where-Object Shown | ForEach-Object { $_.Name }) | Should -Be @('Logs')
        @(($layout | Where-Object Group -eq 'Tools').View | Where-Object Shown).Count | Should -Be 0
        @(($layout | Where-Object Group -eq 'Devices').View | Where-Object Shown).Count | Should -Be 6
        $onHome = @(Get-DeviceInspectorNavigationLayout -Collapsed @('Monitoring') -ActiveView 'Home')
        @(($onHome | Where-Object Group -eq 'Monitoring').View | Where-Object Shown).Count | Should -Be 0
    }

    It 'shows the view on screen in every group that is collapsed, whichever group it is in' -ForEach @(
        @{ Active = 'Device list' }, @{ Active = 'WMI Browser' }, @{ Active = 'Maintenance Windows' }, @{ Active = 'Event Monitoring' }, @{ Active = 'Cache' }, @{ Active = 'Tools' }
    ) {
        $all = @($script:Groups.Name)
        $shown = @(Get-DeviceInspectorNavigationLayout -Collapsed $all -ActiveView $Active | ForEach-Object { $_.View } | Where-Object Shown | ForEach-Object { $_.Name })
        $shown | Should -Be @($Active)
    }

    It 'ignores a collapsed name of no group' {
        $layout = @(Get-DeviceInspectorNavigationLayout -Collapsed @('Gone') -ActiveView '')
        @($layout | Where-Object { -not $_.Expanded }).Count | Should -Be 0
    }
}

Describe 'The window XAML' {
    BeforeAll {
        $script:NavPanels = @{}
        foreach ($el in $script:Xaml.SelectNodes("//*[local-name()='StackPanel']")) {
            $n = Get-ElementName $el
            if ($n -like 'navGroup*') { $script:NavPanels[$n] = $el }
        }
    }

    It 'has one panel for each group, with the header first and the views in the order of the module' {
        $script:NavPanels.Count | Should -Be 6
        foreach ($g in $script:Groups) {
            $panel = $script:NavPanels['navGroup' + $g.Key]
            $panel | Should -Not -BeNullOrEmpty -Because $g.Name
            $children = @($panel.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
            Get-ElementName $children[0] | Should -Be ('btnGroup' + $g.Key)
            $expected = @($g.View | ForEach-Object { $view = $_; $script:XamlViewButton[$view] })
            @($children | Select-Object -Skip 1 | ForEach-Object { Get-ElementName $_ }) | Should -Be $expected -Because $g.Name
        }
    }

    It 'gives each header a name, a tooltip, the header style and a chevron' {
        foreach ($g in $script:Groups) {
            $panel = $script:NavPanels['navGroup' + $g.Key]
            $header = @($panel.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })[0]
            $header.GetAttribute('Style') | Should -Be '{StaticResource NavGroupButtonStyle}'
            $header.GetAttribute('ToolTip') | Should -Be $g.Tooltip
            $header.GetAttribute('AutomationProperties.Name') | Should -Be $g.Name
            $header.GetAttribute('AutomationProperties.ItemStatus') | Should -Be 'Expanded'
            @($header.SelectNodes(".//*[local-name()='TextBlock']"))[0].GetAttribute('Text') | Should -Be $g.Name
            Get-ElementName @($header.SelectNodes(".//*[local-name()='Path']"))[0] | Should -Be ('pathGroup' + $g.Key)
        }
    }

    It 'keeps Home above the groups and sets no Tab index, so that the Tab order is the order on the screen' {
        $stack = $script:NavPanels['navGroupDevices'].ParentNode
        $first = @($stack.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })[0]
        Get-ElementName $first | Should -Be 'btnViewHome'
        foreach ($node in $stack.SelectNodes(".//*[local-name()='Button']")) { $node.HasAttribute('TabIndex') | Should -BeFalse -Because (Get-ElementName $node) }
        $stack.SelectNodes(".//*[local-name()='Button'][starts-with(@*[local-name()='Name'], 'btnView')]").Count | Should -Be 34
    }

    It 'sets a 26 px header style on the theme style of the buttons' {
        $style = $script:Xaml.SelectSingleNode("//*[local-name()='Style'][@*[local-name()='Key']='NavGroupButtonStyle']")
        $style.GetAttribute('BasedOn') | Should -Be '{StaticResource ThemedButtonStyle}'
        ($style.SelectSingleNode("*[local-name()='Setter'][@Property='Height']")).GetAttribute('Value') | Should -Be '26'
    }
}

Describe 'The shell' {
    It 'lists the six headers in the theme call, marked as groups' {
        $text = [System.IO.File]::ReadAllText($script:StartPath)
        foreach ($g in $script:Groups) {
            $text | Should -Match ([regex]::Escape("@{ Name = 'Group $($g.Name)'; Button = `$btnGroup$($g.Key); IsGroup = `$true }"))
            $text | Should -Match ([regex]::Escape("`$btnGroup$($g.Key) = `$window.FindName('btnGroup$($g.Key)')"))
        }
    }

    It 'updates the navigation each time a view is shown' {
        $def = $script:StartAst.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Set-ActiveView' }, $true)
        $def.Extent.Text | Should -Match 'Update-ShellNavigation'
    }

    It 'keeps the headers out of the page list' {
        $def = $script:ShellAst.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq 'Get-ShellPageList' }, $true)
        $def.Extent.Text | Should -Match 'IsGroup'
    }

    It 'wires a click and the Left and Right keys on every header' {
        $text = [System.IO.File]::ReadAllText($script:ShellPath)
        $text | Should -Match 'Header\.Add_Click'
        $text | Should -Match 'Header\.Add_PreviewKeyDown'
        $text | Should -Match 'Key\]::Right'
        $text | Should -Match 'Key\]::Left'
    }

    Context 'the functions on plain controls' {
        BeforeAll {
            foreach ($n in 'Update-ShellNavigation', 'Switch-ShellNavigationGroup') {
                $def = $script:ShellAst.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
                if (-not $def) { throw "function $n not found" }
                . ([scriptblock]::Create($def.Extent.Text))
            }
            function Save-DiPreferences { param($Prefs) $script:SaveCount++ }
        }

        BeforeEach {
            $script:SaveCount = 0
            $script:ViewButtons = @()
            $script:NavGroups = @()
            $script:ConfigViews = @($script:AppConfig.Views)
            foreach ($v in $script:ConfigViews) { if ($v.Name -ne 'Home') { $script:ViewButtons += , @{ Name = $v.Name; Button = [System.Windows.Controls.Button]::new() } } }
            foreach ($g in $script:Groups) {
                $script:ViewButtons += , @{ Name = 'Group ' + $g.Name; Button = [System.Windows.Controls.Button]::new(); IsGroup = $true }
                $script:NavGroups += [pscustomobject]@{ Name = $g.Name; Key = $g.Key; Header = ($script:ViewButtons[-1]).Button; Glyph = [System.Windows.Shapes.Path]::new() }
            }
            $script:NavGlyphExpanded = [System.Windows.Media.Geometry]::Parse('M 0,0 L 4,4 L 8,0')
            $script:NavGlyphCollapsed = [System.Windows.Media.Geometry]::Parse('M 0,0 L 4,4 L 0,8')
            $global:Prefs = @{}
            $script:NavCollapsed = @(Get-DeviceInspectorNavigationCollapsed -Settings $global:Prefs)
            $script:ActiveView = 'Home'
        }

        It 'shows the views of an open group and hides those of a collapsed group, with the state on the header' {
            # The app runs without strict mode, and its view buttons carry IsGroup only for a group. Run the function the same way.
            Set-StrictMode -Off
            Update-ShellNavigation
            $devices = @($script:ViewButtons | Where-Object { $_.Name -in 'Device', 'Device list', 'Report' })
            foreach ($d in $devices) { [string]$d.Button.Visibility | Should -Be 'Visible' }
            $logs = $script:ViewButtons | Where-Object { $_.Name -eq 'Logs' }
            [string]$logs.Button.Visibility | Should -Be 'Collapsed'
            [System.Windows.Automation.AutomationProperties]::GetItemStatus(($script:NavGroups | Where-Object Name -eq 'Devices').Header) | Should -Be 'Expanded'
            [System.Windows.Automation.AutomationProperties]::GetItemStatus(($script:NavGroups | Where-Object Name -eq 'Monitoring').Header) | Should -Be 'Collapsed'
        }

        It 'keeps the view on screen visible in a collapsed group' {
            Set-StrictMode -Off
            $script:ActiveView = 'Logs'
            Update-ShellNavigation
            [string](($script:ViewButtons | Where-Object { $_.Name -eq 'Logs' }).Button.Visibility) | Should -Be 'Visible'
            [string](($script:ViewButtons | Where-Object { $_.Name -eq 'Processes' }).Button.Visibility) | Should -Be 'Collapsed'
        }

        It 'toggles a group, saves the list and shows the change' {
            Set-StrictMode -Off
            Switch-ShellNavigationGroup -Name 'Monitoring'
            @($script:NavCollapsed) | Should -Not -Contain 'Monitoring'
            @($global:Prefs['NavCollapsedGroups']) | Should -Not -Contain 'Monitoring'
            $script:SaveCount | Should -Be 1
            [string](($script:ViewButtons | Where-Object { $_.Name -eq 'Logs' }).Button.Visibility) | Should -Be 'Visible'
            Switch-ShellNavigationGroup -Name 'Monitoring'
            @($script:NavCollapsed) | Should -Contain 'Monitoring'
            [string](($script:ViewButtons | Where-Object { $_.Name -eq 'Logs' }).Button.Visibility) | Should -Be 'Collapsed'
        }

        It 'collapses and expands on request, whatever the state is' {
            Set-StrictMode -Off
            Switch-ShellNavigationGroup -Name 'Devices' -Collapse $true
            Switch-ShellNavigationGroup -Name 'Devices' -Collapse $true
            @($script:NavCollapsed) | Should -Contain 'Devices'
            Switch-ShellNavigationGroup -Name 'Devices' -Collapse $false
            Switch-ShellNavigationGroup -Name 'Devices' -Collapse $false
            @($script:NavCollapsed) | Should -Not -Contain 'Devices'
        }
    }
}

Describe 'The capture script' {
    It 'opens a collapsed group before it looks for a view button' {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot 'tools\guide-capture\steps-guide.ps1'))
        $text | Should -Match 'function Get-ViewButton'
        $text | Should -Match "ItemStatus -eq 'Collapsed'"
        $text | Should -Match 'function Show-View\(\[string\]\$Button\) \{ Invoke-El \(Get-ViewButton \$Button\)'
    }
}
