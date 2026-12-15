#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# The read-only panels in Module\DeviceInspectorPanels.ps1: the client logs. The file is
# dot-sourced by the module, so the functions are tested through the module. No test
# reaches a device: Invoke-Command is mocked.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strPanelsFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorPanels.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guarantee of the panels file' {
    It 'calls no command that changes state, in the functions or in the text sent to the device' {
        $arrForbidden = @(
            'Set-CimInstance', 'New-CimInstance', 'Remove-CimInstance', 'Invoke-CimMethod',
            'Invoke-WmiMethod', 'Set-WmiInstance', 'Remove-WmiObject',
            'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'Remove-Item',
            'Set-Content', 'Add-Content', 'Out-File', 'New-Item', 'Copy-Item', 'Move-Item',
            'Set-Service', 'Start-Service', 'Stop-Service', 'Restart-Service',
            'Start-Process', 'Stop-Process', 'Restart-Computer', 'Stop-Computer',
            'Enable-PSRemoting', 'Set-Item', 'Clear-Content', 'Rename-Item', 'Set-Acl'
        )
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strPanelsFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ } | Sort-Object -Unique)
        $arrCommand.Count | Should -BeGreaterThan 0
        @($arrCommand | Where-Object { $arrForbidden -contains $_ }) | Should -BeNullOrEmpty

        # The remote text is a string, so it is parsed on its own.
        $arrRemoteText = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $objNode.StringConstantType -eq 'SingleQuotedHereString' }, $true) | ForEach-Object { $_.Value })
        $arrRemoteText.Count | Should -BeGreaterThan 1
        foreach ($strText in $arrRemoteText) {
            $objRemoteAst = [System.Management.Automation.Language.Parser]::ParseInput(('param ($LogName, $LogTailLines)' + "`n" + $strText), [ref]$null, [ref]$null)
            $arrRemoteCommand = @($objRemoteAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrRemoteCommand | Where-Object { $arrForbidden -contains $_ }) | Should -BeNullOrEmpty
        }
        (Get-Content -LiteralPath $script:strPanelsFile -Raw) | Should -Not -Match '(?i)New-Object\s+-ComObject|\[activator\]|DeleteCacheElement'
    }

    It 'is dot-sourced by the module before the actions file' {
        $strModule = Get-Content -LiteralPath (Join-Path -Path (Split-Path -Path $script:strPanelsFile -Parent) -ChildPath 'DeviceInspectorCommon.psm1') -Raw
        $intPanels = $strModule.IndexOf("ChildPath 'DeviceInspectorPanels.ps1'")
        $intActions = $strModule.IndexOf("ChildPath 'DeviceInspectorActions.ps1'")
        $intPanels | Should -BeGreaterThan 0
        $intPanels | Should -BeLessThan $intActions
    }

    It 'exports the log functions' {
        foreach ($strName in 'Get-DeviceInspectorClientLogList', 'Read-DeviceInspectorClientLog', 'ConvertFrom-DeviceInspectorLogText', 'Select-DeviceInspectorLogEntry', 'Test-DeviceInspectorLogName') {
            Get-Command -Name $strName -Module DeviceInspectorCommon -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty -Because $strName
        }
    }
}

Describe 'Test-DeviceInspectorLogName' {
    It 'accepts "<Name>"' -ForEach @(
        @{ Name = 'PolicyAgent.log' }
        @{ Name = 'AppEnforce.lo_' }
        @{ Name = 'CcmEval.log' }
        @{ Name = 'WUAHandler-20261213-101500.log' }
        @{ Name = 'ccmsetup (1).log' }
        @{ Name = 'SCNotify_CONTOSO@user_1.log' }
        @{ Name = '_SCNotify_CONTOSO@HOST$_2.log' }
    ) {
        Test-DeviceInspectorLogName -Name $Name | Should -BeTrue
    }

    It 'refuses "<Name>"' -ForEach @(
        @{ Name = '' }
        @{ Name = '..\..\Windows\win.ini' }
        @{ Name = '..log' }
        @{ Name = 'C:\Windows\CCM\Logs\PolicyAgent.log' }
        @{ Name = 'Logs/PolicyAgent.log' }
        @{ Name = '*.log' }
        @{ Name = 'PolicyAgent.txt' }
        @{ Name = 'PolicyAgent.log;Remove-Item' }
        @{ Name = '\\server\share\a.log' }
        @{ Name = "a.log`n" }
        @{ Name = 'a[1]?.log' }
    ) {
        Test-DeviceInspectorLogName -Name $Name | Should -BeFalse
    }
}

Describe 'ConvertFrom-DeviceInspectorLogText' {
    It 'reads a CMTrace line with time, type, component and thread' {
        $strLine = '<![LOG[Successfully received policy assignments.]LOG]!><time="10:15:02.120+300" date="12-13-2026" component="PolicyAgent_RequestAssignments" context="" type="1" thread="4120" file="policyagent.cpp:1810">'
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line @($strLine))
        $arrEntry.Count | Should -Be 1
        $arrEntry[0].Number | Should -Be 1
        $arrEntry[0].Time | Should -Be '2026-12-13 10:15:02.120'
        $arrEntry[0].Type | Should -Be 'Information'
        $arrEntry[0].Component | Should -Be 'PolicyAgent_RequestAssignments'
        $arrEntry[0].Thread | Should -Be '4120'
        $arrEntry[0].Message | Should -Be 'Successfully received policy assignments.'
        $arrEntry[0].ErrorCode | Should -Be ''
    }

    It 'maps type <Code> to <Type>' -ForEach @(
        @{ Code = '0'; Type = 'Information' }
        @{ Code = '1'; Type = 'Information' }
        @{ Code = '2'; Type = 'Warning' }
        @{ Code = '3'; Type = 'Error' }
    ) {
        $strLine = '<![LOG[x]LOG]!><time="08:00:00.000+000" date="1-2-2026" component="c" context="" type="{0}" thread="1" file="">' -f $Code
        $objEntry = @(ConvertFrom-DeviceInspectorLogText -Line @($strLine))[0]
        $objEntry.Type | Should -Be $Type
        $objEntry.Time | Should -Be '2026-01-02 08:00:00.000'
    }

    It 'keeps the first error code of the message' {
        $strLine = '<![LOG[Unmatched exit code (0x87D00324) is considered an execution failure.]LOG]!><time="15:02:11.004+300" date="12-13-2026" component="AppEnforce" context="" type="3" thread="4" file="appexcnlib.cpp:1063">'
        $objEntry = @(ConvertFrom-DeviceInspectorLogText -Line @($strLine))[0]
        $objEntry.ErrorCode | Should -Be '0x87D00324'
        $objEntry.Type | Should -Be 'Error'
    }

    It 'joins a message that runs over more than one line' {
        $arrLine = @(
            '<![LOG[Command line: setup.exe /quiet'
            'second line of the message'
            ']LOG]!><time="09:01:02.5+300" date="12-13-2026" component="AppEnforce" context="" type="1" thread="9" file="">'
            '<![LOG[Next]LOG]!><time="09:01:03.000+300" date="12-13-2026" component="AppEnforce" context="" type="1" thread="9" file="">'
        )
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine)
        $arrEntry.Count | Should -Be 2
        $arrEntry[0].FullMessage | Should -Be ("Command line: setup.exe /quiet`nsecond line of the message")
        $arrEntry[0].Message | Should -Be 'Command line: setup.exe /quiet | second line of the message'
        $arrEntry[0].Time | Should -Be '2026-12-13 09:01:02.500'
        $arrEntry[1].Number | Should -Be 2
        $arrEntry[1].Message | Should -Be 'Next'
    }

    It 'reads the older format with $$< parts' {
        $strLine = 'Client is set to use HTTPS when available.  $$<CcmExec><12-13-2026 10:00:01.123+300><thread=3172 (0xC64)>'
        $objEntry = @(ConvertFrom-DeviceInspectorLogText -Line @($strLine))[0]
        $objEntry.Message | Should -Be 'Client is set to use HTTPS when available.'
        $objEntry.Component | Should -Be 'CcmExec'
        $objEntry.Time | Should -Be '2026-12-13 10:00:01.123'
        $objEntry.Thread | Should -Be '3172 (0xC64)'
        $objEntry.Type | Should -Be ''
    }

    It 'keeps a plain line, and a message that never closed, as entries with no time' {
        $arrLine = @('plain text line', '', '<![LOG[started but the read ended here')
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine)
        $arrEntry.Count | Should -Be 2
        $arrEntry[0].Message | Should -Be 'plain text line'
        $arrEntry[0].Time | Should -Be ''
        $arrEntry[1].Message | Should -Be '<![LOG[started but the read ended here'
    }

    It 'joins the first lines of a read that starts in the middle of a message' {
        $arrLine = @(
            '    DateTime = "20261215002743.455000+000";'
            '};'
            ']LOG]!><time="19:27:43.421+300" date="12-14-2026" component="CcmMessaging" context="" type="2" thread="7496" file="Event.cpp:843">'
            '<![LOG[Next]LOG]!><time="19:27:44.000+300" date="12-14-2026" component="CcmMessaging" context="" type="1" thread="7496" file="">'
        )
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine)
        $arrEntry.Count | Should -Be 2
        $arrEntry[0].Type | Should -Be 'Warning'
        $arrEntry[0].Time | Should -Be '2026-12-14 19:27:43.421'
        $arrEntry[0].Message | Should -Be 'DateTime = "20261215002743.455000+000"; | };'
    }

    It 'removes NUL characters that a torn write leaves in a log' {
        $strLine = ([string][char]0) * 20 + '<![LOG[x]LOG]!><time="08:00:00.000+000" date="1-2-2026" component="c" context="" type="1" thread="1" file="">'
        $objEntry = @(ConvertFrom-DeviceInspectorLogText -Line @($strLine))[0]
        $objEntry.Message | Should -Be 'x'
        $objEntry.Time | Should -Be '2026-01-02 08:00:00.000'
    }

    It 'keeps the lines of a message that never closes when a new record starts' {
        $arrLine = @(
            '<![LOG[torn record'
            'more of it'
            '<![LOG[Next]LOG]!><time="19:27:44.000+300" date="12-14-2026" component="c" context="" type="3" thread="1" file="">'
        )
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine)
        $arrEntry.Count | Should -Be 3
        $arrEntry[0].Message | Should -Be '<![LOG[torn record'
        $arrEntry[1].Message | Should -Be 'more of it'
        $arrEntry[2].Message | Should -Be 'Next'
        $arrEntry[2].Type | Should -Be 'Error'
    }

    It 'returns nothing for no lines' {
        @(ConvertFrom-DeviceInspectorLogText -Line @()).Count | Should -Be 0
    }
}

Describe 'Select-DeviceInspectorLogEntry' {
    BeforeAll {
        $script:arrSample = @(
            [pscustomobject]@{ Type = 'Information'; Component = 'PolicyAgent'; FullMessage = 'Received policy'; ErrorText = '' }
            [pscustomobject]@{ Type = 'Warning'; Component = 'DataTransferService'; FullMessage = 'Retrying'; ErrorText = '' }
            [pscustomobject]@{ Type = 'Error'; Component = 'AppEnforce'; FullMessage = 'Exit code 0x87D00324'; ErrorText = 'The application was not detected.' }
        )
    }

    It 'keeps <Count> entries for type <Type> and text "<Text>"' -ForEach @(
        @{ Type = 'All'; Text = ''; Count = 3 }
        @{ Type = 'Warning'; Text = ''; Count = 2 }
        @{ Type = 'Error'; Text = ''; Count = 1 }
        @{ Type = 'All'; Text = 'policy'; Count = 1 }
        @{ Type = 'All'; Text = '0x87d0'; Count = 1 }
        @{ Type = 'All'; Text = 'not detected'; Count = 1 }
        @{ Type = 'All'; Text = 'DATATRANSFER'; Count = 1 }
        @{ Type = 'Error'; Text = 'policy'; Count = 0 }
    ) {
        @(Select-DeviceInspectorLogEntry -Entry $script:arrSample -Type $Type -Text $Text).Count | Should -Be $Count
    }

    It 'accepts no entries' {
        @(Select-DeviceInspectorLogEntry -Entry @() -Type 'All' -Text 'x').Count | Should -Be 0
    }
}

Describe 'Get-DeviceInspectorClientLogList' {
    It 'returns the folder and the files with a size text' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            [pscustomobject]@{
                Folder       = 'C:\Windows\CCM\Logs'
                FolderSource = 'Default'
                FolderExists = $true
                Files        = @(
                    [pscustomobject]@{ Name = 'AppEnforce.log'; Length = 1536; LastWritten = '2026-12-13 15:02:11' }
                    [pscustomobject]@{ Name = 'PolicyAgent.log'; Length = 2097152; LastWritten = '2026-12-13 14:00:00' }
                )
            }
        }
        $objList = Get-DeviceInspectorClientLogList -ComputerName 'WS01'
        $objList.ComputerName | Should -Be 'WS01'
        $objList.Folder | Should -Be 'C:\Windows\CCM\Logs'
        $objList.FolderExists | Should -BeTrue
        @($objList.Files).Count | Should -Be 2
        $objList.Files[0].Size | Should -Be '1.5 KB'
        $objList.Files[1].Size | Should -Be '2.0 MB'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly -ParameterFilter { $ComputerName -eq 'WS01' -and -not $PSBoundParameters.ContainsKey('Credential') }
    }

    It 'passes a credential only when one is given' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Folder = 'x'; FolderSource = 'Registry'; FolderExists = $false; Files = @() } }
        $objCredential = New-Object -TypeName 'System.Management.Automation.PSCredential' -ArgumentList @('user', (New-Object -TypeName 'System.Security.SecureString'))
        $objList = Get-DeviceInspectorClientLogList -ComputerName 'WS01' -Credential $objCredential
        $objList.FolderExists | Should -BeFalse
        @($objList.Files).Count | Should -Be 0
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly -ParameterFilter { $null -ne $Credential }
    }

    It 'throws when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw 'WinRM cannot complete the operation.' }
        { Get-DeviceInspectorClientLogList -ComputerName 'WS01' } | Should -Throw
    }
}

Describe 'Read-DeviceInspectorClientLog' {
    It 'sends the name and the line count as arguments, never in the script text' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Path = 'C:\Windows\CCM\Logs\AppEnforce.log'; Found = $true; Lines = @() } }
        $null = Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log' -TailLines 500
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0] -eq 'AppEnforce.log' -and $ArgumentList[1] -eq 500 -and $ScriptBlock.ToString() -notmatch 'AppEnforce'
        }
    }

    It 'sends back the text of each line only, without the properties that Get-Content adds' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Path = 'x'; Found = $true; Lines = @() } }
        $null = Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 1 -Exactly -ParameterFilter { $ScriptBlock.ToString() -match '\[string\]\$strLine' }
    }

    It 'refuses a name with a folder and sends nothing' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { }
        { Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name '..\..\Windows\win.ini' } | Should -Throw
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-Command -Times 0 -Exactly
    }

    It 'refuses a line count out of range' {
        { Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log' -TailLines 0 } | Should -Throw
        { Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log' -TailLines 50001 } | Should -Throw
    }

    It 'parses the lines and adds the error text once per code' {
        Mock -ModuleName DeviceInspectorCommon Get-SuiteErrorText { 'The application was not detected after installation completed.' }
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            [pscustomobject]@{
                Path  = 'C:\Windows\CCM\Logs\AppEnforce.log'
                Found = $true
                Lines = @(
                    '<![LOG[Prepared command line]LOG]!><time="15:02:10.120+300" date="12-13-2026" component="AppEnforce" context="" type="1" thread="4" file="">'
                    '<![LOG[Unmatched exit code (0x87D00324) is considered an execution failure.]LOG]!><time="15:02:11.004+300" date="12-13-2026" component="AppEnforce" context="" type="3" thread="4" file="">'
                    '<![LOG[Again 0x87D00324]LOG]!><time="15:02:12.004+300" date="12-13-2026" component="AppEnforce" context="" type="3" thread="4" file="">'
                )
            }
        }
        $objLog = Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log'
        $objLog.Found | Should -BeTrue
        $objLog.LineCount | Should -Be 3
        @($objLog.Entries).Count | Should -Be 3
        $objLog.Entries[0].ErrorText | Should -Be ''
        $objLog.Entries[1].ErrorText | Should -Be 'The application was not detected after installation completed.'
        $objLog.Entries[2].ErrorText | Should -Be 'The application was not detected after installation completed.'
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteErrorText -Times 1 -Exactly
    }

    It 'reports a log that is gone' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Path = 'C:\Windows\CCM\Logs\Old.log'; Found = $false; Lines = @() } }
        $objLog = Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'Old.log'
        $objLog.Found | Should -BeFalse
        @($objLog.Entries).Count | Should -Be 0
    }
}

Describe 'Get-DeviceInspectorClientCache' {
    It 'shapes the items, newest first, and adds up the used size' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            [pscustomobject]@{
                Location = 'C:\Windows\ccmcache'
                SizeMB   = 16384
                Items    = @(
                    [pscustomobject]@{ CacheId = 'a'; ContentId = 'MCM00012'; ContentVersion = '1'; SizeKB = 1; ReferenceCount = 0; Persist = $true; LastReferenced = '2026-12-15 10:00:00'; Location = 'C:\Windows\ccmcache\1' }
                    [pscustomobject]@{ CacheId = 'b'; ContentId = 'Content_x'; ContentVersion = '2'; SizeKB = 2048; ReferenceCount = 1; Persist = $false; LastReferenced = '2026-12-15 11:00:00'; Location = 'C:\Windows\ccmcache\2' }
                )
            }
        }
        $objCache = Get-DeviceInspectorClientCache -ComputerName 'WS01'
        $objCache.Location | Should -Be 'C:\Windows\ccmcache'
        $objCache.SizeMB | Should -Be 16384
        $objCache.UsedKB | Should -Be 2049
        @($objCache.Items | ForEach-Object { $_.CacheId }) | Should -Be @('b', 'a')
        $objCache.Items[0].Size | Should -Be '2.0 MB'
        $objCache.Items[0].PersistText | Should -Be 'No'
        $objCache.Items[1].PersistText | Should -Be 'Yes'
    }

    It 'returns no items for an empty cache' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Location = 'C:\Windows\ccmcache'; SizeMB = 5120; Items = @() } }
        $objCache = Get-DeviceInspectorClientCache -ComputerName 'WS01'
        @($objCache.Items).Count | Should -Be 0
        $objCache.UsedKB | Should -Be 0
    }

    It 'throws when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw 'WinRM cannot complete the operation.' }
        { Get-DeviceInspectorClientCache -ComputerName 'WS01' } | Should -Throw
    }
}
