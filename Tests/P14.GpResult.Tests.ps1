#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# GP result (Module\DeviceInspector.P14.GpResult.ps1). The file is dot-sourced into the
# module. No test reaches a device and no test runs gpresult.exe: the connection function
# runs the script block here, and a small .cmd file in TestDrive stands for gpresult.exe.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P14.GpResult.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    . (Get-Module -Name DeviceInspectorCommon) { . $args[0] } $strFile

    $strReportFolder = (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath 'temp')).FullName
    $strFake = Join-Path -Path $TestDrive -ChildPath 'gpresult-ok.cmd'
    # The fake writes its arguments into the file that follows /h.
    Set-Content -LiteralPath $strFake -Encoding Ascii -Value @(
        '@echo off'
        'set "all=%*"'
        ':next'
        'if /i "%~1"=="/h" goto write'
        'shift'
        'goto next'
        ':write'
        '> "%~2" echo REPORT %all%'
        'exit /b 0'
    )
    $strFailFake = Join-Path -Path $TestDrive -ChildPath 'gpresult-fail.cmd'
    Set-Content -LiteralPath $strFailFake -Encoding Ascii -Value @(
        '@echo off'
        'echo ERROR: no data 1>&2'
        'exit /b 1'
    )
    InModuleScope DeviceInspectorCommon -Parameters @{ Ok = $strFake; Fail = $strFailFake; Folder = $strReportFolder } {
        $script:strTestOk = $Ok
        $script:strTestFail = $Fail
        $script:strGpResultFolder = $Folder
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'GP result' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:strGpResultCommandPath = $script:strTestOk
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
        }
    }

    It 'has a mandatory dry run first in the script block that writes' {
        InModuleScope DeviceInspectorCommon {
            $script:scriptBlockChangeGpResult.Ast.ParamBlock.Parameters[0].Name.VariablePath.UserPath | Should -Be 'DryRun'
        }
    }

    It 'returns the computer report and removes the temporary file' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorGpResult -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'RUN'
            $objResult.Html | Should -BeLike 'REPORT /scope computer /h *'
            $objResult.ReadAt | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
            $objResult.Problems.Count | Should -Be 0
            @(Get-ChildItem -LiteralPath $script:strGpResultFolder -Force).Count | Should -Be 0
        }
    }

    It 'asks for the user and the computer part with a user name' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Get-DeviceInspectorGpResult -ComputerName 'WS01' -UserName 'CONTOSO\user1'
            $objResult.Html | Should -BeLike 'REPORT /user CONTOSO\user1 /h *'
            $objResult.Html | Should -Not -BeLike '*/scope*'
        }
    }

    It 'writes nothing on a dry run' {
        InModuleScope DeviceInspectorCommon {
            $script:strGpResultCommandPath = 'X:\no\such\gpresult.exe'
            $objResult = Get-DeviceInspectorGpResult -ComputerName 'WS01' -DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'DRY RUN'
            $objResult.Html | Should -Be ''
            $objResult.Steps[0] | Should -BeLike 'Dry run: would run gpresult.exe /scope computer /h *'
            @(Get-ChildItem -LiteralPath $script:strGpResultFolder -Force).Count | Should -Be 0
        }
    }

    It 'gives a fixed text when the program makes no report' {
        InModuleScope DeviceInspectorCommon {
            $script:strGpResultCommandPath = $script:strTestFail
            $objResult = Get-DeviceInspectorGpResult -ComputerName 'WS01' -UserName 'CONTOSO\user1'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Problems[0] | Should -Be 'The device made no Group Policy report. The log file has the reason.'
            $objResult.Problems.Count | Should -Be 2
            ($objResult.ProblemDetail -join ' ') | Should -BeLike '*exit code 1*no data*'
            ($objResult.Problems -join ' ') | Should -Not -BeLike '*no data*'
        }
    }

    It 'gives a fixed text when the device does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
            $objResult = Get-DeviceInspectorGpResult -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Problems | Should -Be @('Cannot read WS01. The log file has the reason.')
            $objResult.ProblemDetail | Should -Be @('WinRM cannot complete the operation.')
        }
    }

    It 'refuses a name that is not expected, before it connects' {
        InModuleScope DeviceInspectorCommon {
            { Get-DeviceInspectorGpResult -ComputerName 'WS01;x' } | Should -Throw
            { Get-DeviceInspectorGpResult -ComputerName 'WS01' -UserName 'a" & calc' } | Should -Throw
            { Get-DeviceInspectorGpResult -ComputerName 'WS01' -UserName '/s' } | Should -Throw
            Should -Invoke Invoke-ActionDeviceScript -Times 0 -Exactly
        }
    }
}
