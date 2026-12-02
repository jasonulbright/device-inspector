#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Guard for the load robustness (Q-47): the load can be cancelled. It parses the files and opens no window.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The extracted start script functions read the stand-in controls through scope.')]
param ()

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    $script:ScriptPath = Join-Path $script:Root 'start-deviceinspector.ps1'
    $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ScriptPath, [ref]$null, [ref]$null)
    function Get-FunctionText {
        param([string]$Name)
        $fn = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true)
        if (-not $fn) { throw "Function $Name not found" }
        return $fn.Extent.Text
    }
    $script:CmCall = 'Get-CM[A-Z]\w*|Invoke-CM\w+|Get-CimInstance|Get-WmiObject|Connect-CMSite'
}
Describe 'The load can be cancelled' {
    It 'has a Cancel button on the progress overlay and the overlay takes the click' {
        $script:XamlText = Get-Content -LiteralPath (Join-Path $script:Root 'MainWindow.xaml') -Raw
        $script:XamlText | Should -Match '<Button x:Name="btnCancelWork" Content="Cancel" Style="\{StaticResource SquareInlineButtonStyle\}"'
        $script:XamlText | Should -Match '<Border x:Name="progressOverlay"\s+Visibility="Collapsed"\s+IsHitTestVisible="True"'
    }

    It 'stops the work, drops the runspace and gives the window back when the button is clicked' {
        $text = Get-Content -LiteralPath $script:ScriptPath -Raw
        $text | Should -Match '\$btnCancelWork\s+= \$window\.FindName\(''btnCancelWork''\)'
        $text | Should -Match '\$btnCancelWork\.Add_Click\(\{ Invoke-CancelWork \}\)'
        $fn = Get-FunctionText -Name 'Invoke-CancelWork'
        $fn | Should -Match "\`$script:BgState\['Cancel'\] = \`$true"
        $fn | Should -Match 'Stop-BackgroundWork'
        $fn | Should -Match 'Close-SuiteBgRunspace -Runspace \$script:BgRunspace'
        $fn | Should -Match '\$progressOverlay\.Visibility = \[System\.Windows\.Visibility\]::Collapsed'
        $fn | Should -Not -Match $script:CmCall
    }
}

Describe 'A collection change is not cut off by Cancel or Close (Q-143)' {
    BeforeAll { $script:Shell = Get-Content -LiteralPath $script:ScriptPath -Raw }

    It 'does not stop the pipeline when Cancel is selected during a change, and does not say that nothing was changed' {
        $fn = Get-FunctionText -Name 'Invoke-CancelWork'
        $guard = [regex]::Match($fn, '(?s)if \(\$script:SiteChangeRunning\) \{.*?return\s*\}').Value
        $guard | Should -Match 'It is not stopped'
        $guard | Should -Not -Match 'Stop-BackgroundWork|Nothing was changed'
        $fn.IndexOf('$script:SiteChangeRunning') | Should -BeLessThan $fn.IndexOf('Stop-BackgroundWork')
    }

    It 'marks a real change, not a dry run, and clears the mark when the change ends' {
        $fn = Get-FunctionText -Name 'Start-ActionWork'
        $fn | Should -Match '\$script:SiteChangeRunning = -not \[bool\]\$Arguments\.Parameters\.DryRun'
        $fn | Should -Match '\$script:SiteChangeRunning = \$false'
    }

    It 'keeps the window open while a change runs' {
        $closing = [regex]::Match($script:Shell, '(?s)\$window\.Add_Closing\(\{.*?\r?\n\}\)').Value
        $closing | Should -Match '(?s)if \(\$script:SiteChangeRunning\) \{\s*\$e\.Cancel = \$true'
    }

    It 'checks again after the close warning, which runs a nested message loop' {
        $closing = [regex]::Match($script:Shell, '(?s)\$window\.Add_Closing\(\{.*?\r?\n\}\)').Value
        $warning = $closing.IndexOf('Show-CloseWarningDialog')
        $warning | Should -BeGreaterThan 0
        $after = $closing.Substring($warning)
        $after | Should -Match '(?s)if \(\$script:SiteChangeRunning\) \{\s*\$e\.Cancel = \$true'
        $after.IndexOf('$script:SiteChangeRunning') | Should -BeLessThan $after.IndexOf('$script:WindowClosing = $true')
    }
}

Describe 'Cancel is enabled again for the next background work' {
    It 'enables the button when new work starts, after Cancel disabled it during a change' {
        Add-Type -AssemblyName WindowsBase, PresentationCore, PresentationFramework
        . ([scriptblock]::Create((Get-FunctionText -Name 'Start-BackgroundWork')))
        . ([scriptblock]::Create((Get-FunctionText -Name 'Invoke-CancelWork')))
        function Initialize-BgRunspace { }
        function Stop-BackgroundWork { }
        function Update-ControlState { }
        function Set-StatusText { param($Text) $null = $Text }
        function Add-LogLine { param($Message) $null = $Message }
        $btnCancelWork = [pscustomobject]@{ IsEnabled = $true }
        $txtProgressTitle = [pscustomobject]@{ Text = '' }
        $txtProgressStep = [pscustomobject]@{ Text = '' }
        $progressOverlay = [pscustomobject]@{ Visibility = [System.Windows.Visibility]::Collapsed }
        $script:BgRunspace = [runspacefactory]::CreateRunspace()
        $script:BgRunspace.Open()
        try {
            $work = { param($A, $State) $null = $A; $State.Done = $true }
            Start-BackgroundWork -Title 'Change' -Step 'one' -Arguments @{} -Work $work -OnDone { }
            $script:BgTimer.Stop()
            $script:SiteChangeRunning = $true
            Invoke-CancelWork
            $btnCancelWork.IsEnabled | Should -BeFalse
            $script:SiteChangeRunning = $false
            Start-BackgroundWork -Title 'Read' -Step 'two' -Arguments @{} -Work $work -OnDone { }
            $script:BgTimer.Stop()
            $btnCancelWork.IsEnabled | Should -BeTrue
        }
        finally { $script:BgRunspace.Dispose() }
    }
}
