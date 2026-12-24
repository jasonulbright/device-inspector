#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }

<#
.SYNOPSIS
    Pester 5.x guard: the removed third-party software catalog stays out of the repository.
    The tool must not name that service, read its catalog or install from it.
    The name is built from two parts here, so that this file passes its own check.
    CHANGELOG.md keeps the product name in its history. It must not hold the address of the service.
    Third-party files under Lib (except Lib\SuiteCommon), .git, .claude, node_modules and TestResults are not checked.
#>

BeforeDiscovery {
    $script:Root = Split-Path -Path $PSScriptRoot -Parent
    $script:Files = @(Get-ChildItem -LiteralPath $script:Root -Recurse -File |
            Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1', '.ps1xml', '.json', '.xml', '.xaml', '.csv', '.txt', '.config', '.md', '.yml', '.yaml', '.cmd', '.bat' } |
            Where-Object { $_.FullName.Substring($script:Root.Length) -notmatch '^[\\/]Lib[\\/](?!SuiteCommon)|[\\/](\.git|\.claude|node_modules|TestResults)[\\/]' } |
            ForEach-Object { @{ Path = $_.FullName; Name = $_.FullName.Substring($script:Root.Length + 1) } })
}

Describe 'The removed software catalog stays out of the repository' {
    BeforeAll {
        $script:strRemovedName = 'ruck' + 'zuck'
        $script:strRemovedAddress = $script:strRemovedName + '.tools'
        $script:strReason = 'the {0} feature is removed and must not come back: the tool must not name that service, read its catalog or install from it' -f $script:strRemovedName
    }

    It 'checks at least one PowerShell file' {
        # BeforeDiscovery variables are not visible in the run phase: look again.
        $strRoot = Split-Path -Path $PSScriptRoot -Parent
        @(Get-ChildItem -LiteralPath $strRoot -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1' }).Count | Should -BeGreaterThan 0
    }

    It 'has no file or folder with the name in its path' {
        $strRoot = Split-Path -Path $PSScriptRoot -Parent
        $arrHit = @(Get-ChildItem -LiteralPath $strRoot -Recurse |
                Where-Object { $_.FullName.Substring($strRoot.Length) -notmatch '[\\/](\.git|\.claude|node_modules|TestResults)([\\/]|$)' } |
                Where-Object { $_.Name.IndexOf($script:strRemovedName, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 } |
                ForEach-Object { $_.FullName.Substring($strRoot.Length + 1) })
        $arrHit | Should -BeNullOrEmpty -Because $script:strReason
    }

    It 'has no text of the removed feature in <Name>' -ForEach $script:Files {
        $strText = [System.IO.File]::ReadAllText($Path)
        # The release history names the product. The address of the service is not allowed in any file.
        $strNeedle = $script:strRemovedName
        if ($Name -eq 'CHANGELOG.md') { $strNeedle = $script:strRemovedAddress }
        $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ($strText.IndexOf($strNeedle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $intLine = 0
            foreach ($strLine in ($strText -split "`n")) {
                $intLine++
                if ($strLine.IndexOf($strNeedle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $listLine.Add(('line {0}' -f $intLine)) }
            }
        }
        $listLine | Select-Object -First 5 | Should -BeNullOrEmpty -Because $script:strReason
    }
}
