#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Plain objects stand in for window controls that the cut-out handlers read by scope.')]
param ()

# Key handlers of the window: Ctrl+F, Ctrl+B and Alt+Left on the window, and Enter in the Device box. The handlers are script blocks
# inside the start script and DeviceInspector.Shell.ps1. Each block is cut out of its syntax tree and run with plain objects in place of the
# controls. No window opens. The keyboard state of the computer cannot be set, so the one text that reads it is replaced by a variable.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    function Get-HandlerBlock {
        param ([string]$Path, [string]$Control, [string]$EventName, [string]$ModifierVariable = '')
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
        $arrCall = @($objAst.FindAll({
                    param($objNode)
                    $objNode -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                    $objNode.Expression.Extent.Text -eq $Control -and $objNode.Member.Value -eq $EventName
                }, $true))
        if ($arrCall.Count -ne 1) { throw ('Expected one {0}.{1} call in {2} and found {3}' -f $Control, $EventName, $Path, $arrCall.Count) }
        $strText = $arrCall[0].Arguments[0].Extent.Text
        if ($ModifierVariable) {
            $strKeyboard = '[System.Windows.Input.Keyboard]::Modifiers'
            if (-not $strText.Contains($strKeyboard)) { throw ('The handler of {0} does not read the keyboard modifiers as expected' -f $Control) }
            $strText = $strText.Replace($strKeyboard, $ModifierVariable)
        }
        & ([scriptblock]::Create($strText))
    }

    $script:Window = Get-HandlerBlock -Path (Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1') -Control '$window' -EventName 'Add_PreviewKeyDown' -ModifierVariable '$script:TestModifier'
    $script:DeviceBox = Get-HandlerBlock -Path (Join-Path $script:AppRoot 'start-deviceinspector.ps1') -Control '$txtDevice' -EventName 'Add_KeyDown'

    # Functions that the handlers call. Each one records its call.
    function Switch-ShellSidebar { $script:Calls += 'Switch-ShellSidebar' }
    function Show-ShellPreviousPage { $script:Calls += 'Show-ShellPreviousPage' }
    function Invoke-Inspect { $script:Calls += 'Invoke-Inspect' }

    function New-KeyEvent {
        param ([System.Windows.Input.Key]$Key, [System.Windows.Input.Key]$SystemKey = [System.Windows.Input.Key]::None)
        [pscustomobject]@{ Key = $Key; SystemKey = $SystemKey; Handled = $false }
    }
}

Describe 'Keys of the window' {
    BeforeEach {
        $script:Calls = @()
        $script:TestModifier = [System.Windows.Input.ModifierKeys]::None
        $txtPageSearch = [pscustomobject]@{}
        $txtPageSearch | Add-Member -MemberType ScriptMethod -Name Focus -Value { $script:Calls += 'Focus'; $true }
        $txtPageSearch | Add-Member -MemberType ScriptMethod -Name SelectAll -Value { $script:Calls += 'SelectAll' }
    }

    It 'puts the focus in the page search and selects its text on Ctrl+F' {
        $script:TestModifier = [System.Windows.Input.ModifierKeys]::Control
        $e = New-KeyEvent -Key F
        & $script:Window $null $e
        $script:Calls | Should -Be @('Focus', 'SelectAll')
        $e.Handled | Should -BeTrue
    }

    It 'shows or hides the navigation pane on Ctrl+B' {
        $script:TestModifier = [System.Windows.Input.ModifierKeys]::Control
        $e = New-KeyEvent -Key B
        & $script:Window $null $e
        $script:Calls | Should -Be @('Switch-ShellSidebar')
        $e.Handled | Should -BeTrue
    }

    It 'goes back one page on Alt+Left, which WPF reports as the System key' {
        $script:TestModifier = [System.Windows.Input.ModifierKeys]::Alt
        $e = New-KeyEvent -Key System -SystemKey Left
        & $script:Window $null $e
        $script:Calls | Should -Be @('Show-ShellPreviousPage')
        $e.Handled | Should -BeTrue
    }

    It 'goes back one page on Alt+Left when the key arrives as Left' {
        $script:TestModifier = [System.Windows.Input.ModifierKeys]::Alt
        $e = New-KeyEvent -Key Left
        & $script:Window $null $e
        $script:Calls | Should -Be @('Show-ShellPreviousPage')
        $e.Handled | Should -BeTrue
    }

    # Modifier is the number of the flags: Alt 1, Control 2, Shift 4.
    It 'does nothing for <Name>' -ForEach @(
        @{ Name = 'F with no modifier'; Modifier = 0; Key = 'F'; SystemKey = 'None' }
        @{ Name = 'B with no modifier'; Modifier = 0; Key = 'B'; SystemKey = 'None' }
        @{ Name = 'Left with no modifier'; Modifier = 0; Key = 'Left'; SystemKey = 'None' }
        @{ Name = 'Ctrl+Shift+F'; Modifier = 6; Key = 'F'; SystemKey = 'None' }
        @{ Name = 'Ctrl+Alt+B'; Modifier = 3; Key = 'B'; SystemKey = 'None' }
        @{ Name = 'Ctrl+Left'; Modifier = 2; Key = 'Left'; SystemKey = 'None' }
        @{ Name = 'Alt+F'; Modifier = 1; Key = 'System'; SystemKey = 'F' }
        @{ Name = 'Alt+Shift+Left'; Modifier = 5; Key = 'System'; SystemKey = 'Left' }
    ) {
        $script:TestModifier = [System.Windows.Input.ModifierKeys][int]$Modifier
        $e = New-KeyEvent -Key $Key -SystemKey $SystemKey
        & $script:Window $null $e
        $script:Calls | Should -BeNullOrEmpty
        $e.Handled | Should -BeFalse
    }
}

Describe 'Enter in the Device box' {
    BeforeEach { $script:Calls = @() }

    It 'starts the inspection on Enter' {
        & $script:DeviceBox $null (New-KeyEvent -Key Return)
        $script:Calls | Should -Be @('Invoke-Inspect')
    }

    It 'does not start the inspection on <Key>' -ForEach @(
        @{ Key = 'A' }, @{ Key = 'Tab' }, @{ Key = 'Escape' }, @{ Key = 'Space' }
    ) {
        & $script:DeviceBox $null (New-KeyEvent -Key $Key)
        $script:Calls | Should -BeNullOrEmpty
    }
}
