#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }

<#
.SYNOPSIS
    Pester 5.x guard: the removed third-party software catalog stays out of the repository.
    The tool must not name that service, read its catalog or install from it.
    The name is built from two parts here, so that this file passes its own check.
    CHANGELOG.md keeps the product name in its history. It must not hold the address of the service.
    Not checked: the files that Git ignores (Logs, Reports, TestResults, *.prefs.json, *.windowstate.json, *.local.*),
    the third-party files at the top of Lib, and .git, .claude and node_modules.
#>

BeforeDiscovery {
    $script:Root = Split-Path -Path $PSScriptRoot -Parent
    $script:Files = @(Get-ChildItem -LiteralPath $script:Root -Recurse -File |
            Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1', '.ps1xml', '.json', '.xml', '.xaml', '.csv', '.txt', '.config', '.md', '.yml', '.yaml', '.cmd', '.bat', '.marker', '.gitignore', '' } |
            Where-Object { $_.FullName.Substring($script:Root.Length) -notmatch '^[\\/]Lib[\\/][^\\/]+$|[\\/](\.git|\.claude|node_modules|TestResults|Logs|Reports)[\\/]' } |
            Where-Object { $_.Name -notmatch '\.prefs\.json$|\.windowstate\.json$|\.local\.' } |
            ForEach-Object { @{ Path = $_.FullName; Name = $_.FullName.Substring($script:Root.Length + 1) } })
    # An empty list would make no test, and the guard would pass with nothing checked.
    if ($script:Files.Count -lt 100) { throw ('The guard found only {0} files to check below {1}.' -f $script:Files.Count, $script:Root) }
}

Describe 'The removed software catalog stays out of the repository' {
    BeforeAll {
        $script:strRemovedName = 'ruck' + 'zuck'
        $script:strRemovedAddress = $script:strRemovedName + '.tools'
        $script:strReason = 'the {0} feature is removed and must not come back: the tool must not name that service, read its catalog or install from it' -f $script:strRemovedName
    }

    It 'has no file or folder with the name in its path' {
        $strRoot = Split-Path -Path $PSScriptRoot -Parent
        $arrHit = @(Get-ChildItem -LiteralPath $strRoot -Recurse |
                Where-Object { $_.FullName.Substring($strRoot.Length) -notmatch '[\\/](\.git|\.claude|node_modules|TestResults|Logs|Reports)([\\/]|$)' } |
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
