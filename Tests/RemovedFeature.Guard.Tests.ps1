#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }

<#
.SYNOPSIS
    Pester 5.x guard: the removed third-party software catalog stays out of the repository.
    The tool must not name that service, read its catalog or install from it.
    The name is built from two parts here, so that this file passes its own check.
    Every file is checked: its path, and its text unless it is an image or a program file.
    CHANGELOG.md keeps the product name in its history. It must not hold the address of the service.
    Not checked: the paths that Git ignores (Logs, Reports, TestResults, *.prefs.json, *.windowstate.json, *.local.*),
    the third-party files at the top of Lib, and .git, .claude and node_modules.
#>

BeforeDiscovery {
    . "$PSScriptRoot\SourceFiles.ps1"
    $script:Root = Split-Path -Path $PSScriptRoot -Parent
    # One rule set for the path check and the text check. A rule applies to each part of the path, as in .gitignore.
    # A folder rule needs a separator after the name, so that a file with the name of an ignored folder is checked.
    $strSkip = '^[\\/]Lib[\\/][^\\/]+$|[\\/]\.git([\\/]|$)|[\\/](\.claude|node_modules|TestResults|Logs|Reports)[\\/]|\.local\.|\.prefs\.json([\\/]|$)|\.windowstate\.json([\\/]|$)'
    $arrBinary = '.png', '.jpg', '.jpeg', '.gif', '.bmp', '.ico', '.dll', '.exe', '.pdb', '.zip', '.cab', '.msi'
    $script:Files = @(Get-ChildItem -LiteralPath $script:Root -Recurse -File | Select-SourceFile -Root $script:Root |
            Where-Object { $_.FullName.Substring($script:Root.Length) -notmatch $strSkip } |
            ForEach-Object { @{ Path = $_.FullName; Name = $_.FullName.Substring($script:Root.Length + 1); Binary = ($arrBinary -contains $_.Extension.ToLowerInvariant()) } })
    # An empty list would make no test, and the guard would pass with nothing checked.
    if ($script:Files.Count -lt 100) { throw ('The guard found only {0} files to check below {1}.' -f $script:Files.Count, $script:Root) }
}

BeforeAll {
    . "$PSScriptRoot\SourceFiles.ps1"
}

Describe 'The removed software catalog stays out of the repository' {
    BeforeAll {
        $script:strRemovedName = 'ruck' + 'zuck'
        $script:strRemovedAddress = $script:strRemovedName + '.tools'
        $script:strReason = 'the {0} feature is removed and must not come back: the tool must not name that service, read its catalog or install from it' -f $script:strRemovedName
    }

    It 'has no path and no text of the removed feature in <Name>' -ForEach $script:Files {
        $Name.IndexOf($script:strRemovedName, [System.StringComparison]::OrdinalIgnoreCase) | Should -BeLessThan 0 -Because ('the path of a file must not hold the name; ' + $script:strReason)
        if ($Binary) { return }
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
