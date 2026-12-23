#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# The shipped scripts. They are parsed, not run, except where a test uses a temporary folder
# or a temporary registry key. A script that restarts or signs out is never run.

BeforeDiscovery {
    $script:strScripts = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Scripts'
    $script:arrEntry = @((Get-Content -LiteralPath (Join-Path -Path $script:strScripts -ChildPath 'catalog.json') -Raw | ConvertFrom-Json).scripts |
            ForEach-Object { @{ Path = $_.path; Changes = [bool]$_.changes; Disruptive = [bool]$_.disruptive } })
}

BeforeAll {
    $script:strScripts = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Scripts'

    function Get-ScriptAst([string]$Path) {
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strScripts -ChildPath $Path), [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $objAst
    }

    # Commands that change something: state-changing verbs, the native tools and calls through a variable.
    function Test-ChangingCommand($Command) {
        $strName = $Command.GetCommandName()
        if ($null -eq $strName) { return $true }
        if ($strName -in 'New-Object', 'New-TimeSpan', 'Start-Sleep', 'New-ScheduledTaskAction', 'New-ScheduledTaskTrigger', 'New-ScheduledTaskPrincipal') { return $false }
        # A type that is compiled in memory from source text changes nothing on the device.
        if ($strName -eq 'Add-Type' -and $Command.Extent.Text -match '-(MemberDefinition|TypeDefinition)\b') { return $false }
        if ($strName -match '^(Set|New|Remove|Restart|Stop|Start|Register|Unregister|Enable|Disable|Rename|Clear|Reset|Add|Out-File|Copy|Move)(-|$)') { return $true }
        $strName -match '^(gpupdate|shutdown|logoff|msg|ccmrepair|ccmsetup|schtasks|netsh|regsvr32|sc|certutil)\.exe$'
    }

    function Test-Guarded($Node) {
        $objParent = $Node.Parent
        while ($null -ne $objParent) {
            if ($objParent -is [System.Management.Automation.Language.IfStatementAst]) {
                foreach ($objClause in $objParent.Clauses) {
                    if ($objClause.Item1.Extent.Text -match '\$PSCmdlet\.ShouldProcess\(' -and
                        $Node.Extent.StartOffset -ge $objClause.Item2.Extent.StartOffset -and $Node.Extent.EndOffset -le $objClause.Item2.Extent.EndOffset) { return $true }
                }
            }
            $objParent = $objParent.Parent
        }
        $false
    }
}

Describe 'Shipped script catalog' {
    It 'lists every script file, and only files that exist' {
        $arrFile = @(Get-ChildItem -LiteralPath $script:strScripts -Recurse -Filter '*.ps1' | ForEach-Object { $_.FullName.Substring($script:strScripts.Length + 1).Replace('\', '/') } | Sort-Object)
        $arrListed = @((Get-Content -LiteralPath (Join-Path -Path $script:strScripts -ChildPath 'catalog.json') -Raw | ConvertFrom-Json).scripts.path | Sort-Object)
        $arrListed | Should -Be $arrFile
        $arrFile.Count | Should -Be 66
    }

    It 'keeps every script file inside a category folder' {
        $arrRoot = @(Get-ChildItem -LiteralPath $script:strScripts -File -Filter '*.ps1' | ForEach-Object { $_.Name })
        $arrRoot | Should -BeNullOrEmpty
    }

    It 'gives every catalog entry a different script name' {
        $arrName = @((Get-Content -LiteralPath (Join-Path -Path $script:strScripts -ChildPath 'catalog.json') -Raw | ConvertFrom-Json).scripts.path | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) })
        $arrDuplicate = @($arrName | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
        $arrDuplicate | Should -BeNullOrEmpty
    }

    It 'marks the scripts that restart or sign out as disruptive' {
        $arrDisruptive = @((Get-Content -LiteralPath (Join-Path -Path $script:strScripts -ChildPath 'catalog.json') -Raw | ConvertFrom-Json).scripts | Where-Object disruptive | ForEach-Object { $_.path })
        foreach ($objFile in Get-ChildItem -LiteralPath $script:strScripts -Recurse -Filter '*.ps1') {
            if ((Get-Content -LiteralPath $objFile.FullName -Raw) -match 'shutdown\.exe /r|logoff\.exe|Restart-Computer') {
                $arrDisruptive | Should -Contain ($objFile.FullName.Substring($script:strScripts.Length + 1).Replace('\', '/'))
            }
        }
    }
}

Describe 'Shipped script <Path>' -ForEach $script:arrEntry {
    It 'parses and has a synopsis' {
        (Get-ScriptAst $Path).GetHelpContent().Synopsis | Should -Not -BeNullOrEmpty
    }

    It 'guards every change with ShouldProcess' {
        $objAst = Get-ScriptAst $Path
        $arrBad = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
                Where-Object { (Test-ChangingCommand $_) -and -not (Test-Guarded $_) } | ForEach-Object { $_.Extent.Text })
        $arrBad | Should -BeNullOrEmpty
        $arrMethod = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Invoke-CimMethod' }, $true) |
                Where-Object { $_.Extent.Text -notmatch "'(IsWindowAvailableNow|GetBusinessHours|DetermineIfRebootPending|GetOwner)'" -and -not (Test-Guarded $_) })
        $arrMethod | Should -BeNullOrEmpty
        $arrCom = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and "$($n.Member)" -match '^(RefreshServerComplianceState|Delete)$' }, $true) |
                Where-Object { -not (Test-Guarded $_) })
        $arrCom | Should -BeNullOrEmpty
    }

    It 'declares ShouldProcess when the catalog says it changes something' {
        $strText = Get-Content -LiteralPath (Join-Path -Path $script:strScripts -ChildPath $Path) -Raw
        ($strText -match 'SupportsShouldProcess') | Should -Be $Changes
    }
}

Describe 'Destructive scripts on temporary test objects' {
    It 'deletes temporary files below the given root only, and nothing with WhatIf' {
        $strRoot = Join-Path -Path $TestDrive -ChildPath 'root'
        foreach ($strFile in 'Users\u1\AppData\Local\Temp\a.tmp', 'Windows\Temp\b.tmp', 'Windows\Logs\CBS\c.log', 'Windows\keep.txt', 'Users\u1\Documents\keep.txt', 'Windows\SoftwareDistribution\Download\new.bin') {
            $null = New-Item -ItemType File -Path (Join-Path -Path $strRoot -ChildPath $strFile) -Force
        }
        $strScript = Join-Path -Path $script:strScripts -ChildPath 'FIX\Delete temporary files of all users.ps1'
        foreach ($objFile in Get-ChildItem -LiteralPath $strRoot -Recurse -File) { $objFile.LastWriteTime = (Get-Date).AddDays(-30) }
        (Get-Item -LiteralPath (Join-Path -Path $strRoot -ChildPath 'Windows\SoftwareDistribution\Download\new.bin')).LastWriteTime = Get-Date
        $null = & $strScript -Root $strRoot -WhatIf
        Join-Path -Path $strRoot -ChildPath 'Windows\Temp\b.tmp' | Should -Exist
        $null = & $strScript -Root $strRoot
        Join-Path -Path $strRoot -ChildPath 'Windows\Temp\b.tmp' | Should -Not -Exist
        Join-Path -Path $strRoot -ChildPath 'Users\u1\AppData\Local\Temp\a.tmp' | Should -Not -Exist
        Join-Path -Path $strRoot -ChildPath 'Windows\Logs\CBS\c.log' | Should -Not -Exist
        Join-Path -Path $strRoot -ChildPath 'Windows\keep.txt' | Should -Exist
        Join-Path -Path $strRoot -ChildPath 'Users\u1\Documents\keep.txt' | Should -Exist
        Join-Path -Path $strRoot -ChildPath 'Windows\SoftwareDistribution\Download\new.bin' | Should -Exist
    }

    It 'restores a temporary profile key' {
        $strKey = 'HKCU:\Software\DiP22Test-{0}' -f [guid]::NewGuid().ToString('N')
        try {
            $null = New-Item -Path "$strKey\S-1-5-21-1" -Force
            $null = New-ItemProperty -LiteralPath "$strKey\S-1-5-21-1" -Name 'ProfileImagePath' -Value 'C:\Users\TEMP'
            $null = New-Item -Path "$strKey\S-1-5-21-1.bak" -Force
            $null = New-ItemProperty -LiteralPath "$strKey\S-1-5-21-1.bak" -Name 'State' -Value 256 -PropertyType DWord
            $null = & (Join-Path -Path $script:strScripts -ChildPath 'FIX\Correct a temporary profile.ps1') -ProfileListPath $strKey -UserHivePath "$strKey\none"
            "$strKey\S-1-5-21-1.bak" | Should -Not -Exist
            (Get-ItemProperty -LiteralPath "$strKey\S-1-5-21-1").State | Should -Be 0
            @(Get-ChildItem -LiteralPath $strKey | Where-Object PSChildName -Like '*.temp-*').Count | Should -Be 1
        } finally {
            Remove-Item -LiteralPath $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'writes the policy values below the given key, and nothing with WhatIf' {
        $strKey = 'HKCU:\Software\DiP22Test-{0}' -f [guid]::NewGuid().ToString('N')
        $strScript = Join-Path -Path $script:strScripts -ChildPath 'FIX\Set Windows Update and Delivery Optimization policy.ps1'
        try {
            $null = & $strScript -PolicyRoot $strKey -WhatIf
            $strKey | Should -Not -Exist
            $null = & $strScript -PolicyRoot $strKey
            (Get-ItemProperty -LiteralPath "$strKey\WindowsUpdate\AU").AUOptions | Should -Be 3
            (Get-ItemProperty -LiteralPath "$strKey\DeliveryOptimization").DODownloadMode | Should -Be 2
        } finally {
            Remove-Item -LiteralPath $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'changes the restart data in a temporary key without a service restart' {
        $strKey = 'HKCU:\Software\DiP22Test-{0}' -f [guid]::NewGuid().ToString('N')
        try {
            $null = New-Item -Path $strKey -Force
            $null = New-ItemProperty -LiteralPath $strKey -Name 'RebootBy' -Value 12345 -PropertyType QWord
            $null = & (Join-Path -Path $script:strScripts -ChildPath 'DO\Make pending restart not forced.ps1') -RebootKey $strKey -NoServiceRestart
            (Get-ItemProperty -LiteralPath $strKey).RebootBy | Should -Be 0
        } finally {
            Remove-Item -LiteralPath $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
