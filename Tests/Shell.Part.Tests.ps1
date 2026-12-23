#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The extracted functions read the global preferences.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Plain objects stand in for window controls that the extracted functions read by scope.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# Logic of DeviceInspector.Shell.ps1. The file uses the controls of the window, so each function is cut out of
# its syntax tree and defined here, with plain objects in place of the controls.

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:PartPath = Join-Path $script:AppRoot 'DeviceInspector.Shell.ps1'
    $script:PartText = [System.IO.File]::ReadAllText($script:PartPath)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:PartPath, [ref]$null, [ref]$null)
    foreach ($n in 'Get-ShellSessionText', 'Set-ShellWarning', 'Update-ShellRecentList', 'Sync-ShellSession', 'Reset-ShellSession',
        'Get-ShellPageList', 'Save-ShellConnectionSetting', 'Save-ShellReinstallOption', 'Save-ShellUpdateOption', 'Get-ShellUpdateLastText') {
        $def = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $n }, $true)
        if (-not $def) { throw "function $n not found" }
        . ([scriptblock]::Create($def.Extent.Text))
    }
    # Functions of the start script and of the page file that these functions call.
    function Save-DiPreferences { param($Prefs) $script:Saved = $Prefs }
    function Add-LogLine { param($Text) $script:LogLines += $Text }
    function Set-StatusText { param($Text) $script:Status = $Text }
    function Update-AppFilter { }
    function Clear-LogView { }
    function Clear-CacheView { }
    function Clear-PageView { param($ComputerName) $script:ClearedFor = $ComputerName }
    function Update-ControlState { }
    function Update-StatusBarSummary { }
}

Describe 'Connection row state' {
    BeforeEach {
        $script:SessionName = ''
        $script:LogLines = @()
        $global:Prefs = @{ RecentDevices = @(); WinRmPort = 0; WinRmUseSsl = $false }
        $window = [pscustomobject]@{ Title = '' }
        $txtSession = [pscustomobject]@{ Text = '' }
        $txtSessionWarning = [pscustomobject]@{ Text = ''; Visibility = 'Collapsed' }
        $btnDisconnect = [pscustomobject]@{ IsEnabled = $false }
        $cboRecentDevices = [pscustomobject]@{ ItemsSource = @() }
    }

    It 'names the device in the window title and in the recent list' {
        Sync-ShellSession -ComputerName 'WS01'
        $window.Title | Should -Match 'WS01'
        $btnDisconnect.IsEnabled | Should -BeTrue
        @($cboRecentDevices.ItemsSource) | Should -Contain 'WS01'
    }

    It 'does not keep a name that is not a device name' {
        Sync-ShellSession -ComputerName 'not a name'
        @($cboRecentDevices.ItemsSource) | Should -BeNullOrEmpty
    }

    It 'shows each warning on its own line and hides the text without one' {
        Set-ShellWarning -Text 'First.', '', 'Second.'
        @($txtSessionWarning.Text -split [Environment]::NewLine) | Should -Be @('Warning: First.', 'Warning: Second.')
        $txtSessionWarning.Visibility | Should -Be 'Visible'
        Set-ShellWarning
        $txtSessionWarning.Visibility | Should -Be 'Collapsed'
    }

    It 'removes the data of the device from the views' {
        $gridFacts = [pscustomobject]@{ ItemsSource = @(1) }
        $gridUpdates = [pscustomobject]@{ ItemsSource = @(1) }
        $gridCollections = [pscustomobject]@{ ItemsSource = @(1) }
        $gridDeployments = [pscustomobject]@{ ItemsSource = @(1) }
        $txtSummary = [pscustomobject]@{ Text = 'x' }
        $txtVerdict = [pscustomobject]@{ Text = 'x' }
        $txtFindings = [pscustomobject]@{ Text = 'x'; Visibility = 'Visible' }
        $txtProblems = [pscustomobject]@{ Text = 'x' }
        $btnViewProblems = [pscustomobject]@{ Content = 'Problems (2)' }
        $script:EmptySummaryText = 'Empty'
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS01' }
        $script:SessionName = 'WS01'
        Reset-ShellSession
        $script:Inspection | Should -BeNullOrEmpty
        $script:SessionName | Should -Be ''
        @($gridFacts.ItemsSource) | Should -BeNullOrEmpty
        $btnViewProblems.Content | Should -Be 'Problems'
        $txtSummary.Text | Should -Be 'Empty'
        $script:ClearedFor | Should -Be '(none)'
        $txtSession.Text | Should -Be 'Not connected.'
        $btnDisconnect.IsEnabled | Should -BeFalse
    }

    It 'refuses a port that is not a number and keeps the old one' {
        $txtPort = [pscustomobject]@{ Text = 'abc' }
        $chkUseSsl = [pscustomobject]@{ IsChecked = $false }
        $script:IsBusy = $false
        Save-ShellConnectionSetting | Should -BeFalse
        $global:Prefs.WinRmPort | Should -Be 0
    }
}

Describe 'Update values of the Options window' {
    BeforeEach {
        $global:Prefs = @{ UpdateCheckEnabled = $true; UpdateCheckIntervalHours = 24; UpdateLastCheckUtc = '' }
        $script:Dialog = @{ Ui = @{
                chkUpdateAuto     = [pscustomobject]@{ IsChecked = $false }
                txtUpdateInterval = [pscustomobject]@{ Text = ' 48 ' }
            }
        }
    }

    It 'saves both values' {
        Save-ShellUpdateOption | Should -BeNullOrEmpty
        $global:Prefs['UpdateCheckEnabled'] | Should -BeFalse
        $global:Prefs['UpdateCheckIntervalHours'] | Should -Be 48
    }

    It 'saves nothing when the interval is wrong' {
        $script:Dialog.Ui.txtUpdateInterval.Text = '0'
        Save-ShellUpdateOption | Should -Match '^Check Interval in Hours'
        $global:Prefs['UpdateCheckEnabled'] | Should -BeTrue
        $global:Prefs['UpdateCheckIntervalHours'] | Should -Be 24
    }

    It 'shows no check yet, and the stored time as local time' {
        Get-ShellUpdateLastText -Prefs $global:Prefs | Should -Be 'No check yet.'
        $global:Prefs['UpdateLastCheckUtc'] = '2026-12-22T08:30:00Z'
        Get-ShellUpdateLastText -Prefs $global:Prefs | Should -Match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$'
    }
}

Describe 'Client reinstall values of the Options window' {
    BeforeEach {
        $global:Prefs = @{ ReinstallUsePkiCert = $false; ReinstallNoCrlCheck = $false; ReinstallManagementPoint = ''; ReinstallSource = ''; ReinstallSiteCode = ''; ReinstallArgument = '' }
        $script:Dialog = @{ Ui = @{
                chkReinstallPki      = [pscustomobject]@{ IsChecked = $true }
                chkReinstallNoCrl    = [pscustomobject]@{ IsChecked = $true }
                txtReinstallMp       = [pscustomobject]@{ Text = ' mp01.contoso.com ' }
                txtReinstallSource   = [pscustomobject]@{ Text = '\\server01\client files' }
                txtReinstallSiteCode = [pscustomobject]@{ Text = 'XYZ' }
                txtReinstallArgument = [pscustomobject]@{ Text = '/logon FSP=fsp01.contoso.com' }
            }
        }
    }

    It 'saves every value' {
        Save-ShellReinstallOption | Should -BeNullOrEmpty
        $global:Prefs['ReinstallUsePkiCert'] | Should -BeTrue
        $global:Prefs['ReinstallNoCrlCheck'] | Should -BeTrue
        $global:Prefs['ReinstallManagementPoint'] | Should -Be 'mp01.contoso.com'
        $global:Prefs['ReinstallSource'] | Should -Be '\\server01\client files'
        $global:Prefs['ReinstallSiteCode'] | Should -Be 'XYZ'
        $global:Prefs['ReinstallArgument'] | Should -Be '/logon FSP=fsp01.contoso.com'
    }

    It 'saves nothing when one value is wrong' {
        $script:Dialog.Ui.txtReinstallSiteCode.Text = 'TOOLONG'
        Save-ShellReinstallOption | Should -Match '^Site Code'
        $global:Prefs['ReinstallUsePkiCert'] | Should -BeFalse
        $global:Prefs['ReinstallManagementPoint'] | Should -BeNullOrEmpty
    }
}

Describe 'Session card' {
    It 'names the device, the client and a pending restart' {
        $text = Get-ShellSessionText -Probe ([pscustomobject]@{
                ComputerName = 'WS01'; AuthenticationMode = 'Kerberos'; ClientInstalled = $true; ClientVersion = '5.00.9999.1000'
                ServiceState = 'Running'; SiteCode = 'AB1'
                OperatingSystem = $null; Domain = $null; PartOfDomain = $false; PowerShellVersion = $null; ManagementPoint = $null; UptimeText = $null; PendingRestart = [pscustomobject]@{ Client = $false; ComponentServicing = $true; WindowsUpdate = $false; FileRename = $false }
            })
        $text | Should -Match 'Connected to WS01 \(Kerberos\)\.'
        $text | Should -Match 'CcmExec Running\. Site AB1\.'
        $text | Should -Match 'Restart pending: Yes\.'
    }

    It 'says that there is no client' {
        Get-ShellSessionText -Probe ([pscustomobject]@{ ComputerName = 'WS01'; AuthenticationMode = 'Kerberos'; ClientInstalled = $false; SiteCode = $null; OperatingSystem = $null; Domain = $null; PartOfDomain = $false; PowerShellVersion = $null; ManagementPoint = $null; UptimeText = $null; PendingRestart = $null }) |
            Should -Match 'No Configuration Manager client was found\.'
    }
}

Describe 'Page list' {
    It 'lists every page except the home page' {
        # The app runs without strict mode, and its view buttons carry IsGroup only for a group. Run the function the same way.
        Set-StrictMode -Off
        $script:ViewButtons = @(@{ Name = 'Home'; Button = $null }, @{ Name = 'Logs'; Button = $null })
        $script:ViewMeta = @{ Home = @{ Title = 'Home'; Subtitle = 'h' }; Logs = @{ Title = 'Logs'; Subtitle = 'l' } }
        @(Get-ShellPageList).Name | Should -Be @('Logs')
    }
}

Describe 'Home text and Alternate Credentials' {
    It 'names Alternate Credentials in the text of the Home view, which tells which account the tool uses' {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot 'MainWindow.xaml'))
        $match = [regex]::Match($text, 'Text="(Enter a device name, then select Connect or Inspect\.[^"]*)"')
        $match.Success | Should -BeTrue
        $match.Groups[1].Value | Should -Match 'Alternate Credentials'
    }
}

Describe 'No credential in the window' {
    It 'has no password box and asks for no account in <Name>' -ForEach @(@{ Name = 'DeviceInspector.Shell.ps1' }, @{ Name = 'MainWindow.xaml' }) {
        $text = [System.IO.File]::ReadAllText((Join-Path $script:AppRoot $Name))
        # The window asks for an alternate credential with the standard Windows dialog (Get-Credential, Q-258). It has no box of its own for a password.
        $text | Should -Not -Match 'PasswordBox|PSCredential|SecureString|ConvertTo-SecureString'
        # The boxes of the User Applications page show the applications of a user; they take no account.
        $text | Should -Not -Match 'x:Name="(?!(txt|cbo)UserApp)(txt|cbo)\w*(User|Password|Account|Credential)\w*"'
    }
}
