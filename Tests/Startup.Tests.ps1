#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Start-up without the Configuration Manager console: the message is plain text,
# the start script stops with exit code 2, and no raw exception reaches the user.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The guard text that the tests run reads these variables by name.')]
param ()

BeforeAll {
    . "$PSScriptRoot\TestHelpers.ps1"
    Import-AppModule
    $script:ShellPath = Join-Path $script:AppRoot 'start-deviceinspector.ps1'
}

Describe 'Test-DeviceInspectorConsole without the ConfigurationManager module' {
    BeforeEach {
        Mock Resolve-ConfigurationManagerModulePath { $null } -ModuleName DeviceInspectorCommon
    }

    It 'reports the console as not available with a plain message' {
        $r = Test-DeviceInspectorConsole
        $r.Available | Should -BeFalse
        $r.Path | Should -Be ''
        $r.Message | Should -BeLike 'The Configuration Manager console is not installed on this computer.*'
    }

    It 'writes no PowerShell error text such as a stack trace or exception type' {
        (Test-DeviceInspectorConsole).Message | Should -Not -Match 'Exception|at <ScriptBlock>|CategoryInfo|FullyQualifiedErrorId'
    }

    It 'makes Connect-InspectorSite throw the plain message and keep it as the raw text' {
        $err = $null
        # Connect-InspectorSite is a private function of the module.
        try { InModuleScope DeviceInspectorCommon { Connect-InspectorSite -SiteServer 'sms01.contoso.com' -SiteCode 'MCM' } } catch { $err = $_.Exception }
        $err | Should -Not -BeNullOrEmpty
        $err.Message | Should -BeLike 'The Configuration Manager console is not installed*'
        $err.Data['RawText'] | Should -Be $err.Message
    }
}

Describe 'Test-DeviceInspectorConsole with the ConfigurationManager module' {
    It 'reports the console as available and gives the path' {
        Mock Resolve-ConfigurationManagerModulePath { 'C:\Fake\ConfigurationManager.psd1' } -ModuleName DeviceInspectorCommon
        $r = Test-DeviceInspectorConsole
        $r.Available | Should -BeTrue
        $r.Path | Should -Be 'C:\Fake\ConfigurationManager.psd1'
        $r.Message | Should -Be ''
    }
}

Describe 'Start script start-up order' {
    BeforeAll {
        $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ShellPath, [ref]$null, [ref]$null)
        $script:Text = Get-Content -LiteralPath $script:ShellPath -Raw
    }

    It 'checks the console after it imports the module and before it opens the window' {
        $import = $script:Text.IndexOf('Import-Module -Name $__modulePath')
        $check = $script:Text.IndexOf('Test-DeviceInspectorConsole')
        $load = $script:Text.IndexOf('XamlReader]::Load')
        $import | Should -BeGreaterThan 0
        $check | Should -BeGreaterThan $import
        $load | Should -BeGreaterThan $check
    }

    It 'stops with exit code 2 and shows the plain message when the console is missing' {
        $ifs = @($script:Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -match '__console\.Available' }, $true))
        $ifs.Count | Should -BeGreaterThan 0
        $body = $ifs[0].Clauses[0].Item2.Extent.Text
        $body | Should -Match 'Write-Warning -Message \$__console\.Message'
        $body | Should -Match 'MessageBox\]::Show\(\$__console\.Message'
        $body | Should -Match 'exit 2'
    }

    It 'shows no exception text in that branch' {
        $ifs = @($script:Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -match '__console\.Available' }, $true))
        $ifs[0].Clauses[0].Item2.Extent.Text | Should -Not -Match '\.Exception'
    }

    It 'relaunches itself in an STA thread before it loads WPF' {
        $sta = $script:Text.IndexOf("GetApartmentState() -ne 'STA'")
        $wpf = $script:Text.IndexOf('Add-Type -AssemblyName PresentationFramework')
        $sta | Should -BeGreaterThan 0
        $wpf | Should -BeGreaterThan $sta
    }
}

Describe 'STA guard command line' {
    BeforeAll {
        $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ShellPath, [ref]$null, [ref]$null)
        Import-Module (Join-Path $script:AppRoot 'Lib\SuiteCommon\SuiteCommon.psd1') -Global -DisableNameChecking -ErrorAction SilentlyContinue
        if (-not ('StaGuardTest.Shell32' -as [type])) {
            Add-Type -Namespace StaGuardTest -Name Shell32 -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("shell32.dll", SetLastError = true)]
public static extern System.IntPtr CommandLineToArgvW([System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.LPWStr)] string lpCmdLine, out int pNumArgs);
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern System.IntPtr LocalFree(System.IntPtr hMem);
'@
        }

        function Split-CommandLine {
            param([string]$CommandLine)
            $count = 0
            $ptr = [StaGuardTest.Shell32]::CommandLineToArgvW($CommandLine, [ref]$count)
            try {
                $result = @()
                for ($i = 0; $i -lt $count; $i++) {
                    $result += [Runtime.InteropServices.Marshal]::PtrToStringUni([Runtime.InteropServices.Marshal]::ReadIntPtr($ptr, $i * [IntPtr]::Size))
                }
                return , $result
            }
            finally { [void][StaGuardTest.Shell32]::LocalFree($ptr) }
        }

        $guard = $script:Ast.Find({ param($n) $n -is [System.Management.Automation.Language.IfStatementAst] -and $n.Clauses[0].Item1.Extent.Text -match 'GetApartmentState' }, $true)
        # The guard body without its exit statement, written for a script block that the test runs.
        $statements = @($guard.Clauses[0].Item2.Statements | Where-Object { $_ -isnot [System.Management.Automation.Language.ExitStatementAst] })
        $script:GuardText = $guard.Extent.Text
        $script:GuardBody = (($statements | ForEach-Object { $_.Extent.Text }) -join "`r`n").Replace('$PSCommandPath', '$PSCommandPathTest')
        $script:TrickyPath = "C:\Jason's Tools\Q 1\start-deviceinspector.ps1"
    }

    It 'builds the command line with Get-SuiteStaRelaunchArgument and adds no quotes by hand' {
        $script:GuardText | Should -Match 'Get-SuiteStaRelaunchArgument\s+-ScriptPath\s+\$PSCommandPath'
        $script:GuardText | Should -Match 'ConvertTo-SuiteNativeArgument\s+-Value'
        $script:GuardText | Should -Match 'Start-Process\s+-FilePath\s+\$psExe\s+-ArgumentList\s+\$strArgument'
        $script:GuardText | Should -Not -Match '-replace'
        $script:GuardText | Should -Not -Match "'`"\{0\}`"'"
    }

    It 'imports SuiteCommon from the Lib folder before it builds the command line' {
        $script:GuardText.IndexOf('Lib\SuiteCommon\SuiteCommon.psd1') | Should -BeGreaterThan -1
        $script:GuardText.IndexOf('Lib\SuiteCommon\SuiteCommon.psd1') | Should -BeLessThan ([regex]::Match($script:GuardText, '\$strArgument\s*=\s*Get-SuiteStaRelaunchArgument').Index)
    }

    It 'passes <Name> as one argument each, with no character lost' -ForEach @(
        @{ Name = 'a value that ends in a backslash'; Value = @('WS01\') }
        @{ Name = 'a value that ends in two backslashes'; Value = @('WS01\\') }
        @{ Name = 'a value with a space that ends in a backslash'; Value = @('C:\Dir With Space\') }
        @{ Name = 'a value with a quote'; Value = @('PC"2') }
        @{ Name = 'a value in quotes'; Value = @('"WS01"') }
        @{ Name = 'a value with a backslash before a quote'; Value = @('a\"b') }
        @{ Name = 'a value with an apostrophe and a space'; Value = @("O'Brien PC") }
        @{ Name = 'the switches of the command line'; Value = @('/?', '-debug', '--no-elevate') }
        @{ Name = 'a device name and a switch after a value that ends in a backslash'; Value = @('WS01\', '-debug', 'x y') }
        @{ Name = 'no value'; Value = @() }
    ) {
        $script:captured = $null
        Mock Start-Process { $script:captured = $ArgumentList }
        Mock Stop-Transcript {}
        $PSCommandPathTest = $script:TrickyPath
        $__argument = @($Value)
        & ([scriptblock]::Create($script:GuardBody))
        $script:captured | Should -BeOfType ([string])
        $argv = Split-CommandLine -CommandLine ('powershell.exe ' + $script:captured)
        $argv | Should -Contain '-STA'
        $at = [array]::IndexOf($argv, '-File')
        $at | Should -BeGreaterThan 0
        $argv[$at + 1] | Should -Be $script:TrickyPath
        $argv.Count | Should -Be ($at + 2 + $Value.Count)
        for ($i = 0; $i -lt $Value.Count; $i++) { $argv[$at + 2 + $i] | Should -BeExactly $Value[$i] }
    }

    It 'gives the values to a real new process as the script received them' {
        $out = Join-Path $TestDrive 'received.txt'
        $child = Join-Path $TestDrive 'child dir\received child.ps1'
        [void](New-Item -ItemType Directory -Path (Split-Path -Parent $child) -Force)
        $lines = @(
            'param([string]$ComputerName = '''')'
            '$all = [string[]]@(@($ComputerName) + @($args) | ForEach-Object { [string]$_ })'
            ('[System.IO.File]::WriteAllLines(''{0}'', $all)' -f $out.Replace("'", "''"))
        )
        [System.IO.File]::WriteAllText($child, ($lines -join "`r`n"), (New-Object System.Text.UTF8Encoding($true)))
        $values = @('C:\Dir With Space\', 'PC"2', 'WS01\\', "O'Brien PC")
        $script:captured = $null
        Mock Start-Process { $script:captured = $ArgumentList }
        Mock Stop-Transcript {}
        $PSCommandPathTest = $child
        $__argument = $values
        & ([scriptblock]::Create($script:GuardBody))
        $info = New-Object System.Diagnostics.ProcessStartInfo
        $info.FileName = (Get-Process -Id $PID).Path
        $info.Arguments = '-NonInteractive ' + $script:captured
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $process = [System.Diagnostics.Process]::Start($info)
        try {
            $process.WaitForExit(120000) | Should -BeTrue
            $process.ExitCode | Should -Be 0
        }
        finally {
            if (-not $process.HasExited) { $process.Kill() }
            $process.Dispose()
        }
        Test-Path -LiteralPath $out | Should -BeTrue
        $received = @([System.IO.File]::ReadAllLines($out))
        $received.Count | Should -Be $values.Count
        for ($i = 0; $i -lt $values.Count; $i++) { $received[$i] | Should -BeExactly $values[$i] }
    }
}
