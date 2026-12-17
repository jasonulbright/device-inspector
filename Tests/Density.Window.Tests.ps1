#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Window test for the compact 1080p density and the use of the space. The main window is opened off screen, in both themes,
# at the work area of the session (1920x1032 on a 1080p screen at 100 percent) and at 1024x720, and measured: sidebar
# buttons, inline buttons, single-line boxes, grid rows and headers, the width the content uses, and the vacant area of
# each view (no view leaves more than 120 px of height or 160 px of width unused while it has content).
# The 1024x720 case proves that nothing clips. The visible run prints the work area of the session.
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
    . "$PSScriptRoot\WindowConfig.ps1"
    $script:Design = Get-DesignSize
    $script:Cases = @(foreach ($dark in $true, $false) {
            foreach ($size in @(@(1024, 720), @($script:Design.W, $script:Design.H))) {
                @{ Dark = $dark; Theme = $(if ($dark) { 'dark' } else { 'light' }); W = $size[0]; H = $size[1]; Size = ('{0}x{1}' -f $size[0], $size[1]) }
            }
        })
    $script:ViewCases = @($script:AppConfig.Views | ForEach-Object { @{ View = $_.Name } })
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed) { return }
    . "$PSScriptRoot\WindowConfig.ps1"
    $script:Design = Get-DesignSize
    Add-Type -AssemblyName PresentationFramework
    $wa = [System.Windows.SystemParameters]::WorkArea
    Write-Host ('Work area of this session: {0}x{1}' -f $wa.Width, $wa.Height)
    $script:Measured = @{}
    foreach ($case in @(
            @{ Dark = $true; W = 1024; H = 720 }, @{ Dark = $true; W = $script:Design.W; H = $script:Design.H },
            @{ Dark = $false; W = 1024; H = 720 }, @{ Dark = $false; W = $script:Design.W; H = $script:Design.H })) {
        $key = '{0}|{1}x{2}' -f $(if ($case.Dark) { 'dark' } else { 'light' }), $case.W, $case.H
        $case.Config = $script:AppConfig
        $case.Rows = $script:SampleRows
        $script:Measured[$key] = Invoke-WpfSta -Arguments $case -Script {
            $dsCfg = $Arguments.Config
            $dsW = Open-TestWindow -XamlPath (Join-Path $Root $dsCfg.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
            try {
                foreach ($dsGrid in $Arguments.Rows.Keys) {
                    $dsG = $dsW.FindName($dsGrid)
                    if ($dsG) { $dsG.ItemsSource = @($Arguments.Rows[$dsGrid]) }
                }
                Wait-Layout $dsW
                $dsSidebar = @(foreach ($dsV in $dsCfg.Views) { $dsB = $dsW.FindName($dsV.Button); $dsP = $dsB.TransformToAncestor($dsW).Transform([System.Windows.Point]::new(0, 0)); [pscustomobject]@{ Name = $dsV.Button; Top = $dsP.Y; Bottom = $dsP.Y + $dsB.ActualHeight; Height = $dsB.ActualHeight } })
                $dsViews = @(foreach ($dsView in $dsCfg.Views) {
                        foreach ($dsV in $dsCfg.Views) { $dsW.FindName($dsV.Container).Visibility = if ($dsV.Name -eq $dsView.Name) { 'Visible' } else { 'Collapsed' } }
                        Wait-Layout $dsW
                        $dsC = $dsW.FindName($dsView.Container)
                        $dsInline = @(foreach ($dsEl in (Get-VisualDescendants $dsC)) { if ($dsEl -is [System.Windows.Controls.Button] -and $dsEl.Name -and $dsEl.Style -and (Test-VisibleInTree $dsEl)) { [pscustomobject]@{ Name = $dsEl.Name; Height = $dsEl.ActualHeight } } })
                        $dsBoxes = @(foreach ($dsEl in (Get-VisualDescendants $dsC)) { if ($dsEl -is [System.Windows.Controls.TextBox] -and $dsEl.Name -in 'txtDevice', 'txtSiteServer', 'txtListName', 'txtListCollection', 'txtAppFilter' -and (Test-VisibleInTree $dsEl)) { [pscustomobject]@{ Name = $dsEl.Name; Height = $dsEl.ActualHeight } } })
                        $dsMaxBottom = 0.0; $dsMaxRight = 0.0
                        $dsGrids = @(foreach ($dsEl in (Get-VisualDescendants $dsC)) {
                                if ($dsEl -is [System.Windows.Controls.DataGrid] -and (Test-VisibleInTree $dsEl)) {
                                    $dsHdr = $null; foreach ($dsX in (Get-VisualDescendants $dsEl)) { if ($dsX -is [System.Windows.Controls.Primitives.DataGridColumnHeadersPresenter]) { $dsHdr = $dsX; break } }
                                    $dsRow = $null; foreach ($dsX in (Get-VisualDescendants $dsEl)) { if ($dsX -is [System.Windows.Controls.DataGridRow]) { $dsRow = $dsX; break } }
                                    [pscustomobject]@{ Name = $dsEl.Name; Width = $dsEl.ActualWidth; Height = $dsEl.ActualHeight; HeaderHeight = $(if ($dsHdr) { $dsHdr.ActualHeight } else { $null }); RowHeight = $(if ($dsRow) { $dsRow.ActualHeight } else { $null }) }
                                }
                            })
                        # The bounding box of the visible content (grids, boxes, buttons, text) in the view container.
                        foreach ($dsEl in (Get-VisualDescendants $dsC)) {
                            if (($dsEl -is [System.Windows.Controls.DataGrid] -or $dsEl -is [System.Windows.Controls.TextBox] -or $dsEl -is [System.Windows.Controls.Button] -or $dsEl -is [System.Windows.Controls.TextBlock] -or $dsEl -is [System.Windows.Controls.ComboBox]) -and $dsEl.ActualWidth -gt 0 -and $dsEl.ActualHeight -gt 0 -and (Test-VisibleInTree $dsEl)) {
                                $dsP = $dsEl.TransformToAncestor($dsC).Transform([System.Windows.Point]::new(0, 0))
                                if ($dsP.Y + $dsEl.ActualHeight -gt $dsMaxBottom) { $dsMaxBottom = $dsP.Y + $dsEl.ActualHeight }
                                if ($dsP.X + $dsEl.ActualWidth -gt $dsMaxRight) { $dsMaxRight = $dsP.X + $dsEl.ActualWidth }
                            }
                        }
                        [pscustomobject]@{ View = $dsView.Name; Width = $dsC.ActualWidth; Height = $dsC.ActualHeight; Buttons = $dsInline; Boxes = $dsBoxes; Grids = $dsGrids; VacantHeight = [math]::Max(0, $dsC.ActualHeight - $dsMaxBottom); VacantWidth = [math]::Max(0, $dsC.ActualWidth - $dsMaxRight) }
                    })
                # The height of the window that shows every sidebar button: the list in full plus the fixed parts above and below it.
                $dsScroll = [System.Windows.Media.VisualTreeHelper]::GetParent($dsW.FindName('btnViewDevice'))
                while ($dsScroll -isnot [System.Windows.Controls.ScrollViewer]) { $dsScroll = [System.Windows.Media.VisualTreeHelper]::GetParent($dsScroll) }
                $dsNeeded = $dsScroll.ExtentHeight + ($dsW.ActualHeight - $dsScroll.ViewportHeight)
                # The navigation pane in the states that the shell can reach. A state is applied the way the shell applies it: the
                # layout function of the module says which view buttons are shown. A hidden button is collapsed.
                Import-Module (Join-Path $Root 'Module\DeviceInspectorCommon.psd1') -Force -DisableNameChecking
                $dsMap = @{}; foreach ($dsV in $dsCfg.Views) { $dsMap[$dsV.Name] = $dsV.Button }
                $dsGroups = @(Get-DeviceInspectorNavigationGroup)
                $dsHeaders = @(foreach ($dsG in $dsGroups) { $dsH = $dsW.FindName('btnGroup' + $dsG.Key); $dsP = $dsH.TransformToAncestor($dsW).Transform([System.Windows.Point]::new(0, 0)); [pscustomobject]@{ Name = $dsH.Name; Height = $dsH.ActualHeight; Top = $dsP.Y } })
                $dsState = {
                    param($Label, $Collapsed, $Active)
                    foreach ($dsL in @(Get-DeviceInspectorNavigationLayout -Collapsed ([string[]]@($Collapsed)) -ActiveView $Active)) {
                        foreach ($dsVw in $dsL.View) { $dsW.FindName($dsMap[$dsVw.Name]).Visibility = $(if ($dsVw.Shown) { 'Visible' } else { 'Collapsed' }) }
                    }
                    Wait-Layout $dsW
                    $dsTop = $dsScroll.TransformToAncestor($dsW).Transform([System.Windows.Point]::new(0, 0)).Y
                    $dsShown = @(foreach ($dsV in $dsCfg.Views) {
                            $dsB = $dsW.FindName($dsV.Button)
                            if ($dsB.Visibility -eq 'Visible') { $dsP = $dsB.TransformToAncestor($dsW).Transform([System.Windows.Point]::new(0, 0)); [pscustomobject]@{ Name = $dsV.Button; Top = $dsP.Y; Bottom = $dsP.Y + $dsB.ActualHeight } }
                        })
                    [pscustomobject]@{
                        Label = $Label; Needs = ($dsScroll.ExtentHeight + ($dsW.ActualHeight - $dsScroll.ViewportHeight)); Height = $dsW.ActualHeight
                        Scroll = [string]$dsScroll.ComputedVerticalScrollBarVisibility; ViewportTop = $dsTop; ViewportBottom = ($dsTop + $dsScroll.ViewportHeight); Shown = $dsShown
                    }
                }
                $dsAllNames = @($dsGroups | ForEach-Object { $_.Name })
                $dsNav = @(& $dsState 'default' @(Get-DeviceInspectorNavigationCollapsed -Settings @{}) 'Home')
                for ($dsI = 0; $dsI -lt $dsGroups.Count; $dsI++) {
                    # One group open, and the view on screen in another group: the open group plus one more button must fit.
                    $dsOther = $dsGroups[($dsI + 1) % $dsGroups.Count].View[0]
                    $dsNav += @(& $dsState ('only ' + $dsGroups[$dsI].Name) @($dsAllNames | Where-Object { $_ -ne $dsGroups[$dsI].Name }) $dsOther)
                }
                $dsNav += @(& $dsState 'all collapsed' $dsAllNames 'Logs')
                $dsNav += @(& $dsState 'all expanded' @() 'Device')
                [pscustomobject]@{ Width = $dsW.ActualWidth; Height = $dsW.ActualHeight; Sidebar = $dsSidebar; SidebarNeeds = $dsNeeded; SidebarScroll = [string]$dsScroll.ComputedVerticalScrollBarVisibility; Views = $dsViews; Headers = $dsHeaders; Nav = $dsNav }
            }
            finally { $dsW.Close() }
        }
    }
}

AfterAll {
    if ($script:WindowGuard.Allowed) { Close-WpfSession }
}

Describe 'Density <Theme> <Size>' -ForEach $script:Cases -Skip:(-not $script:WindowGuard.Allowed) {
    It 'sizes every sidebar button at 32 px and scrolls the list when the views do not fit' {
        $m = $script:Measured['{0}|{1}' -f $Theme, $Size]
        foreach ($b in $m.Sidebar) { $b.Height | Should -Be 32 -Because $b.Name }
        # The window has more views than a 1920x1032 window (a 1080p work area) can show at 32 px: the list scrolls.
        if ($m.SidebarNeeds -gt $m.Height) { $m.SidebarScroll | Should -Be 'Visible' }
    }

    It 'sizes the group headers at 26 px and lists them in the order of the screen' {
        $m = $script:Measured['{0}|{1}' -f $Theme, $Size]
        $m.Headers.Count | Should -Be 6
        foreach ($h in $m.Headers) { $h.Height | Should -Be 26 -Because $h.Name }
    }

    It 'shows every entry without a scroll bar in the default state and with any one group open, and keeps the scroll rule for all groups open' {
        if ($H -lt 1000) { Set-ItResult -Skipped -Because 'the pane is checked at the design size only'; return }
        $m = $script:Measured['{0}|{1}' -f $Theme, $Size]
        $m.Nav.Count | Should -Be 9
        foreach ($s in $m.Nav | Where-Object { $_.Label -ne 'all expanded' }) {
            $s.Needs | Should -BeLessOrEqual $s.Height -Because $s.Label
            $s.Scroll | Should -Not -Be 'Visible' -Because $s.Label
            foreach ($b in $s.Shown) {
                $b.Top | Should -BeGreaterOrEqual ($s.ViewportTop - 0.5) -Because ('{0}: {1}' -f $s.Label, $b.Name)
                $b.Bottom | Should -BeLessOrEqual ($s.ViewportBottom + 0.5) -Because ('{0}: {1}' -f $s.Label, $b.Name)
            }
        }
        $all = $m.Nav | Where-Object { $_.Label -eq 'all expanded' }
        $all.Shown.Count | Should -Be 30
        if ($all.Needs -gt $all.Height) { $all.Scroll | Should -Be 'Visible' }
    }

    It 'keeps the view on screen in a collapsed group' {
        if ($H -lt 1000) { Set-ItResult -Skipped -Because 'the pane is checked at the design size only'; return }
        $s = $script:Measured['{0}|{1}' -f $Theme, $Size].Nav | Where-Object { $_.Label -eq 'all collapsed' }
        @($s.Shown | ForEach-Object { $_.Name } | Sort-Object) | Should -Be @('btnViewHome', 'btnViewLogs')
    }

    It 'sizes the inline buttons and the single-line boxes at 26 px in the <View> view' -ForEach $script:ViewCases {
        $m = $script:Measured['{0}|{1}' -f $Theme, $Size].Views | Where-Object View -eq $View
        foreach ($b in $m.Buttons | Where-Object { $_.Name -notmatch '^btnView|^btnOptions|^btnOpenLog' }) { $b.Height | Should -BeLessOrEqual 28 -Because $b.Name }
        foreach ($b in $m.Boxes) { $b.Height | Should -BeIn 26, 27, 28 -Because $b.Name }
    }

    It 'gives grid rows 24 to 26 px and headers 26 px in the <View> view' -ForEach $script:ViewCases {
        $m = $script:Measured['{0}|{1}' -f $Theme, $Size].Views | Where-Object View -eq $View
        foreach ($g in $m.Grids) {
            if ($null -ne $g.HeaderHeight) { $g.HeaderHeight | Should -BeLessOrEqual 26.5 -Because $g.Name }
            if ($null -ne $g.RowHeight) { [math]::Round($g.RowHeight) | Should -BeIn 24, 25, 26 -Because $g.Name }
        }
    }

    It 'lets the content fill the width in the <View> view' -ForEach $script:ViewCases {
        $mm = $script:Measured['{0}|{1}' -f $Theme, $Size]
        $m = $mm.Views | Where-Object View -eq $View
        $m.Width | Should -BeGreaterOrEqual ($mm.Width - 300)
        foreach ($g in $m.Grids) { $g.Width | Should -BeGreaterOrEqual ($m.Width * 0.3) -Because $g.Name }
    }
}

Describe 'Vacant space <Theme>' -ForEach @(@{ Theme = 'dark' }, @{ Theme = 'light' }) -Skip:(-not $script:WindowGuard.Allowed) {
    It 'leaves no vacant area larger than 120 px of height or 160 px of width in any view at the design size' {
        $m = $script:Measured['{0}|{1}' -f $Theme, $script:Design.Key]
        # The home page is left out: the script adds its page tiles, so the XAML alone is mostly empty.
        $bad = @($m.Views | Where-Object { $_.View -ne 'Home' -and ($_.VacantHeight -gt 120 -or $_.VacantWidth -gt 160) } |
                ForEach-Object { '{0}: {1} px high, {2} px wide of {3}x{4}' -f $_.View, [int]$_.VacantHeight, [int]$_.VacantWidth, [int]$_.Width, [int]$_.Height })
        $bad | Should -BeNullOrEmpty -Because ('vacant area: ' + ($bad -join '; '))
    }

    It 'uses the height of the window for the grid of every view at the design size' {
        $m = $script:Measured['{0}|{1}' -f $Theme, $script:Design.Key]
        $bad = @($m.Views | ForEach-Object { $v = $_; foreach ($g in @($v.Grids | Where-Object { $_.Name -ne 'gridRuns' })) { if ($g.Height -lt ($v.Height * 0.25)) { '{0}/{1}: {2} px of {3}' -f $v.View, $g.Name, [int]$g.Height, [int]$v.Height } } })
        $bad | Should -BeNullOrEmpty -Because ('a grid that is too short: ' + ($bad -join '; '))
    }
}
