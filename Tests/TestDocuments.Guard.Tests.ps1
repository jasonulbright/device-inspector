#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
param ()

# The documents that describe the tests must not state a fact that the code contradicts.

BeforeAll {
    $script:strRepositoryRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:strTestPlan = [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath 'TESTPLAN.md'))
    $script:strReadme = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepositoryRoot -ChildPath 'README.md'))
    $script:strSuiteCommon = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepositoryRoot -ChildPath 'Lib\SuiteCommon\SuiteCommon.psm1'))
}

Describe 'TESTPLAN.md' {
    It 'does not say that the settings save is not atomic, because the save writes a temporary file and replaces the settings file' {
        $script:strSuiteCommon | Should -Match 'File\]::Replace\('
        $script:strTestPlan | Should -Not -Match 'not atomic'
    }

    It 'holds no table of counts, which go stale with each release' {
        $script:strTestPlan | Should -Not -Match '(?m)^\|\s*Passed\s*\|'
        $script:strTestPlan | Should -Not -Match 'Measured\s+\d{4}-\d{2}-\d{2}'
    }
}

Describe 'README.md, section Tests' {
    It 'describes no skip of the button guard test, because <Name> has no skip' -ForEach @(
        @{ Name = 'Theme.Guard.Tests.ps1' }, @{ Name = 'ButtonStyle.Guard.Tests.ps1' }
    ) {
        $script:strReadme | Should -Not -Match 'button guard test skips'
        [System.IO.File]::ReadAllText((Join-Path -Path $PSScriptRoot -ChildPath $Name)) | Should -Not -Match '-Skip\b|Set-ItResult'
    }
}
