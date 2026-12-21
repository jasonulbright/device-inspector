#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Window test for the Alternate Credentials button (Q-258). The main window opens off screen at 1024x640 and at the design size, in
# both themes. The test proves that the button is in the window, inside its edge, bold, and has a tooltip and an accessibility name,
# and that it does not overlap another control of the connection row. The standard Windows dialog is not opened (no automation can fill it).
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    $script:Cases = @(foreach ($dark in $true, $false) {
            foreach ($size in @(@(1024, 640), @(1440, 900))) {
                @{ Dark = $dark; Theme = $(if ($dark) { 'dark' } else { 'light' }); W = $size[0]; H = $size[1]; Size = ('{0}x{1}' -f $size[0], $size[1]) }
            }
        })
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed) { return }
    . "$PSScriptRoot\WindowConfig.ps1"
    Add-Type -AssemblyName PresentationFramework
    $script:Measured = @{}
    foreach ($dark in $true, $false) {
        foreach ($size in @(@(1024, 640), @(1440, 900))) {
            $case = @{ Dark = $dark; W = $size[0]; H = $size[1]; Config = $script:AppConfig }
            $script:Measured[('{0}|{1}x{2}' -f $(if ($dark) { 'dark' } else { 'light' }), $size[0], $size[1])] = Invoke-WpfSta -Arguments $case -Script {
                $win = Open-TestWindow -XamlPath (Join-Path $Root $Arguments.Config.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
                try {
                    Wait-Layout $win
                    $button = $win.FindName('btnCredential')
                    $names = 'btnConnect', 'btnDisconnect', 'btnPing', 'cboRecentDevices', 'txtPort', 'chkUseSsl', 'btnCredential'
                    $boxes = @(foreach ($n in $names) {
                            $el = $win.FindName($n)
                            if (-not $el -or -not (Test-VisibleInTree $el)) { continue }
                            $p = $el.TransformToAncestor($win).Transform([System.Windows.Point]::new(0, 0))
                            [pscustomobject]@{ Name = $n; Left = [math]::Round($p.X, 1); Top = [math]::Round($p.Y, 1); Right = [math]::Round($p.X + $el.ActualWidth, 1); Bottom = [math]::Round($p.Y + $el.ActualHeight, 1) }
                        })
                    [pscustomobject]@{
                        Found       = [bool]$button
                        Content     = [string]$button.Content
                        ToolTip     = [string]$button.ToolTip
                        AutoName    = [System.Windows.Automation.AutomationProperties]::GetName($button)
                        Bold        = ($button.FontWeight -eq [System.Windows.FontWeights]::Bold -or $button.FontWeight.ToOpenTypeWeight() -ge 600)
                        Enabled     = [bool]$button.IsEnabled
                        Controls    = $boxes
                        WindowWidth = [math]::Round($win.ActualWidth, 1)
                    }
                }
                finally { $win.Close() }
            }
        }
    }
}

AfterAll { if ($script:WindowGuard.Allowed) { Close-WpfSession } }

Describe 'The Alternate Credentials button (<Theme> <Size>)' -ForEach $script:Cases {
    BeforeAll { if ($script:WindowGuard.Allowed) { $script:M = $script:Measured[('{0}|{1}' -f $Theme, $Size)] } }

    It 'is in the window with a Title Case label, a tooltip and an accessibility name' -Skip:(-not $script:WindowGuard.Allowed) {
        $script:M.Found | Should -BeTrue
        $script:M.Content | Should -Be 'Alternate Credentials'
        $script:M.ToolTip | Should -Not -BeNullOrEmpty
        $script:M.AutoName | Should -Be 'Alternate Credentials'
        $script:M.Enabled | Should -BeTrue
    }

    It 'is bold' -Skip:(-not $script:WindowGuard.Allowed) {
        $script:M.Bold | Should -BeTrue
    }

    It 'is inside the window and overlaps no control of the connection row' -Skip:(-not $script:WindowGuard.Allowed) {
        $me = @($script:M.Controls | Where-Object Name -eq 'btnCredential')
        $me.Count | Should -Be 1
        $me[0].Right | Should -BeLessOrEqual $script:M.WindowWidth
        foreach ($o in @($script:M.Controls | Where-Object Name -ne 'btnCredential')) {
            $sameRow = ($me[0].Top -lt $o.Bottom) -and ($o.Top -lt $me[0].Bottom)
            if ($sameRow) { ($me[0].Right -le ($o.Left + 0.5) -or $o.Right -le ($me[0].Left + 0.5)) | Should -BeTrue -Because ('btnCredential overlaps {0}' -f $o.Name) }
        }
    }
}
