#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between blocks.')]
param ()

# Q-273: checks of the ccmsetup file before it runs, a delete that compares the final path, a size limit for a
# script file, the stop of child processes, and a log that two windows can write.
# No test reaches a device or an internet service.

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'P20P21.TestHelpers.ps1')
    $script:strRepository = Split-Path -Path $PSScriptRoot -Parent
    $script:strRead = "[pscustomobject]@{ ManagementPoint = 'mp01.contoso.com'; SiteCode = 'XYZ'; ClientVersion = '5.00'; ClientService = `$true; CacheSizeMB = 5120; UsePkiCert = `$false; NoCrlCheck = `$false; Property = [ordered]@{ SMSSITECODE = 'XYZ' } }"
    $script:strArgument = & (Get-Module -Name DeviceInspectorCommon) { $script:scriptBlockP27SetupArgument.ToString() }
    function Invoke-Setup {
        Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($false, 'Install', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Client setup file check' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-Process { }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ Id = 1 } }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
        Mock -ModuleName DeviceInspectorCommon Start-Service { }
        Mock -ModuleName DeviceInspectorCommon New-Item { }
        Mock -ModuleName DeviceInspectorCommon Remove-Item { }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Select-String { }
        Mock -ModuleName DeviceInspectorCommon Invoke-WebRequest { }
        Mock -ModuleName DeviceInspectorCommon Get-Service { [pscustomobject]@{ Status = 'Running' } }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ ClientVersion = '5.00' } }
        Mock -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US' } } }
        Mock -ModuleName DeviceInspectorCommon Get-Item { [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = 'ccmsetup.exe'; ProductName = 'Microsoft Configuration Manager'; FileVersion = '5.00.9146.1012' } } }
    }

    It 'downloads over https first, with a time limit and no redirect' {
        $null = Invoke-Setup
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -eq 'https://mp01.contoso.com/CCM_Client/ccmsetup.exe' -and $TimeoutSec -eq 120 -and $MaximumRedirection -eq 0 }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 1 -Exactly
    }

    It 'uses http only when https fails, and the file is checked in the same way' {
        Mock -ModuleName DeviceInspectorCommon Invoke-WebRequest { if ($Uri -like 'https://*') { throw 'no https' } }
        $objResult = Invoke-Setup
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like 'http://*' }
        ($objResult.Steps -join ' ') | Should -Match 'over http\.'
        Should -Invoke -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature -Times 1 -Exactly
    }

    It 'uses the copy on the device when neither address answers' {
        Mock -ModuleName DeviceInspectorCommon Invoke-WebRequest { throw 'no answer' }
        $objResult = Invoke-Setup
        ($objResult.Steps -join ' ') | Should -Match 'The copy on the device is used'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-WebRequest -Times 2 -Exactly
    }

    It 'runs a file from Microsoft Corporation only: <Name>' -ForEach @(
        @{ Name = 'another Microsoft signer'; Subject = 'CN=Microsoft Windows, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'; Status = 'Valid' }
        @{ Name = 'another publisher'; Subject = 'CN=Contoso Ltd, O=Contoso Ltd'; Status = 'Valid' }
        @{ Name = 'a signature that is not valid'; Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation'; Status = 'HashMismatch' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature ({ [pscustomobject]@{ Status = $Status; SignerCertificate = [pscustomobject]@{ Subject = $Subject } } }.GetNewClosure())
        (Invoke-Setup).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }

    It 'runs a file with the name, product and version of ccmsetup.exe only: <Name>' -ForEach @(
        @{ Name = 'original file name'; Original = 'notepad.exe'; Product = 'Microsoft Configuration Manager'; Version = '5.00.9146.1012' }
        @{ Name = 'product'; Original = 'ccmsetup.exe'; Product = 'Microsoft Windows Operating System'; Version = '5.00.9146.1012' }
        @{ Name = 'version'; Original = 'ccmsetup.exe'; Product = 'Microsoft Configuration Manager'; Version = '10.0.26100.1' }
        @{ Name = 'empty version'; Original = 'ccmsetup.exe'; Product = 'Microsoft Configuration Manager'; Version = '' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-Item ({ [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = $Original; ProductName = $Product; FileVersion = $Version } } }.GetNewClosure())
        $objResult = Invoke-Setup
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'Nothing ran'
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }

    It 'checks the copy on the device before a removal' {
        Mock -ModuleName DeviceInspectorCommon Get-Item ({ [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = 'other.exe'; ProductName = 'Other'; FileVersion = '1.0' } } })
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Setup' -ArgumentList @($false, 'Uninstall', '', '', $false, 5, "''", $script:strRead, $null, $script:strArgument)
        $objResult.Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }

    Context 'The generated install script' {
        BeforeAll {
            $script:strText = Get-DeviceInspectorClientInstallScript -ManagementPoint 'mp01.contoso.com' -SiteCode 'XYZ'
        }

        It 'has no syntax error and no plain http address' {
            $arrError = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($script:strText, [ref]$null, [ref]$arrError)
            @($arrError).Count | Should -Be 0
            $script:strText | Should -Not -Match 'http://\$'
            $script:strText | Should -Match "'https', 'http'"
        }

        It 'checks the signer, the file name, the product and the version before it starts the file' {
            $intCheck = $script:strText.IndexOf('OriginalFilename')
            $intStart = $script:strText.IndexOf('Start-Process')
            $intCheck | Should -BeGreaterThan 0
            $intCheck | Should -BeLessThan $intStart
            $script:strText | Should -Match 'Microsoft Corporation'
            $script:strText | Should -Match 'Configuration Manager'
            $script:strText | Should -Match '-TimeoutSec 120'
        }

        Context 'When the script runs' {
            BeforeEach {
                Mock New-Item { }
                Mock Remove-Item { }
                Mock Start-Process { }
                Mock Invoke-WebRequest { }
                Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation' } } }
                Mock Get-Item { [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = 'ccmsetup.exe'; ProductName = 'Microsoft Configuration Manager'; FileVersion = '5.00.9146.1012' } } }
            }

            It 'starts a file that passes the check' {
                & ([scriptblock]::Create($script:strText))
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like 'https://mp01.contoso.com/*' }
                Should -Invoke Start-Process -Times 1 -Exactly
            }

            It 'starts nothing for a file with another signer' {
                Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Microsoft Windows, O=Microsoft Corporation' } } }
                { & ([scriptblock]::Create($script:strText)) } | Should -Throw
                Should -Invoke Start-Process -Times 0 -Exactly
            }

            It 'starts nothing for a file with another name' {
                Mock Get-Item { [pscustomobject]@{ VersionInfo = [pscustomobject]@{ OriginalFilename = 'notepad.exe'; ProductName = 'Microsoft Configuration Manager'; FileVersion = '5.00.9146.1012' } } }
                { & ([scriptblock]::Create($script:strText)) } | Should -Throw
                Should -Invoke Start-Process -Times 0 -Exactly
            }

            It 'uses http when https fails' {
                Mock Invoke-WebRequest { if ($Uri -like 'https://*') { throw 'no https' } }
                & ([scriptblock]::Create($script:strText)) 3>$null
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter { $Uri -like 'http://*' }
                Should -Invoke Start-Process -Times 1 -Exactly
            }
        }
    }
}

Describe 'Delete temporary files of all users: the final path' {
    BeforeAll {
        $script:strScript = Join-Path -Path $script:strRepository -ChildPath 'Scripts\FIX\Delete temporary files of all users.ps1'
        $script:strRoot = Join-Path -Path $TestDrive -ChildPath 'root'
        $strTemp = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp'
        $null = New-Item -ItemType Directory -Path $strTemp -Force
        $strFile = Join-Path -Path $strTemp -ChildPath 'old.tmp'
        Set-Content -LiteralPath $strFile -Value 'x'
        (Get-Item -LiteralPath $strFile).LastWriteTime = (Get-Date).AddDays(-30)
        $null = & $script:strScript -Root $script:strRoot -WhatIf
    }

    It 'deletes an old read-only file' {
        $strReadOnly = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp\readonly.tmp'
        Set-Content -LiteralPath $strReadOnly -Value 'x'
        $objFile = Get-Item -LiteralPath $strReadOnly
        $objFile.LastWriteTime = (Get-Date).AddDays(-30)
        $objFile.Attributes = $objFile.Attributes -bor [System.IO.FileAttributes]::ReadOnly
        $null = & $script:strScript -Root $script:strRoot
        $strReadOnly | Should -Not -Exist
    }

    It 'keeps an item when its final path is not the expected path' {
        $strFile = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp\keep.tmp'
        Set-Content -LiteralPath $strFile -Value 'x'
        [DeviceInspectorNative.SafeDelete]::DeleteIfPath($strFile, (Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp\other.tmp')) | Should -Be 1
        $strFile | Should -Exist
    }

    It 'deletes an item when the final path is the expected path' {
        $strFile = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp\drop.tmp'
        Set-Content -LiteralPath $strFile -Value 'x'
        $strExpected = [DeviceInspectorNative.SafeDelete]::FinalPath($strFile)
        [DeviceInspectorNative.SafeDelete]::DeleteIfPath($strFile, $strExpected) | Should -Be 0
        $strFile | Should -Not -Exist
    }

    It 'keeps a folder that is not empty, with its attributes: <Mode>' -ForEach @(@{ Mode = 'current Windows'; Classic = $false }, @{ Mode = 'delete before the Ex class'; Classic = $true }) {
        try {
            [DeviceInspectorNative.SafeDelete]::UseClassicOnly = $Classic
            $strFolder = Join-Path -Path $script:strRoot -ChildPath ('Windows\Temp\full' + [int]$Classic)
            $null = New-Item -ItemType Directory -Path $strFolder -Force
            Set-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath 'a.txt') -Value 'x'
            $objFolder = Get-Item -LiteralPath $strFolder
            $objFolder.Attributes = $objFolder.Attributes -bor [System.IO.FileAttributes]::Hidden
            [DeviceInspectorNative.SafeDelete]::DeleteIfPath($strFolder, [DeviceInspectorNative.SafeDelete]::FinalPath($strFolder)) | Should -Be 2
            $strFolder | Should -Exist
            ((Get-Item -LiteralPath $strFolder -Force).Attributes -band [System.IO.FileAttributes]::Hidden) | Should -Be ([int][System.IO.FileAttributes]::Hidden)
        } finally {
            [DeviceInspectorNative.SafeDelete]::UseClassicOnly = $false
        }
    }

    It 'deletes a normal file and a read-only file with the delete before the Ex class' {
        try {
            [DeviceInspectorNative.SafeDelete]::UseClassicOnly = $true
            foreach ($strName in 'classic-a.tmp', 'classic-b.tmp') {
                $strFile = Join-Path -Path $script:strRoot -ChildPath ('Windows\Temp\' + $strName)
                Set-Content -LiteralPath $strFile -Value 'x'
                if ($strName -eq 'classic-b.tmp') { (Get-Item -LiteralPath $strFile).Attributes = [System.IO.FileAttributes]::ReadOnly }
                [DeviceInspectorNative.SafeDelete]::DeleteIfPath($strFile, [DeviceInspectorNative.SafeDelete]::FinalPath($strFile)) | Should -Be 0
                $strFile | Should -Not -Exist
            }
        } finally {
            [DeviceInspectorNative.SafeDelete]::UseClassicOnly = $false
        }
    }

    It 'deletes below a root that is itself a junction' {
        $strLink = Join-Path -Path $TestDrive -ChildPath 'rootlink'
        $null = New-Item -ItemType Junction -Path $strLink -Value $script:strRoot
        try {
            $strFile = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp\viaroot.tmp'
            Set-Content -LiteralPath $strFile -Value 'x'
            (Get-Item -LiteralPath $strFile).LastWriteTime = (Get-Date).AddDays(-30)
            $null = & $script:strScript -Root $strLink
            $strFile | Should -Not -Exist
        } finally {
            [System.IO.Directory]::Delete($strLink)
        }
    }
}

Describe 'Script file size' {
    It 'reads a small file and refuses a file over the limit' {
        $strSmall = Join-Path -Path $TestDrive -ChildPath 'small.ps1'
        $strBig = Join-Path -Path $TestDrive -ChildPath 'big.ps1'
        Set-Content -LiteralPath $strSmall -Value 'Get-Date'
        $objBig = [System.IO.File]::Create($strBig)
        try { $objBig.SetLength(5MB) } finally { $objBig.Dispose() }
        InModuleScope DeviceInspectorCommon -Parameters @{ Small = $strSmall; Big = $strBig } {
            param($Small, $Big)
            (Read-DeviceInspectorScriptFile -Path $Small).Text | Should -Match 'Get-Date'
            { Read-DeviceInspectorScriptFile -Path $Big } | Should -Throw '*larger than 4 MB*'
        }
    }
}

Describe 'Child processes of a timed-out run' {
    BeforeAll {
        # The stop block of the App-V action, read from the source text. The test runs it alone, so no program starts.
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspector.P28.AppV.ps1'), [ref]$null, [ref]$null)
        $objAssignment = $objAst.Find({ param($objNode) $objNode -is [System.Management.Automation.Language.AssignmentStatementAst] -and $objNode.Left.Extent.Text -eq '$scriptBlockStopChild' }, $true)
        $objAssignment | Should -Not -BeNullOrEmpty
        $script:strStopChild = $objAssignment.Right.Extent.Text
    }

    BeforeEach {
        $script:listStopped = New-Object -TypeName 'System.Collections.Generic.List[int]'
        Mock Stop-Process { foreach ($intId in $Id) { $script:listStopped.Add($intId) } }
    }

    It 'stops the processes that the program started, children first' {
        Mock Get-CimInstance {
            if ($Filter -like '*= 7') { [pscustomobject]@{ ProcessId = 70; CreationDate = (Get-Date).AddMinutes(1) } }
            elseif ($Filter -like '*= 70') { [pscustomobject]@{ ProcessId = 700; CreationDate = (Get-Date).AddMinutes(1) } }
            elseif ($Filter -like '*= 8') { [pscustomobject]@{ ProcessId = 800; CreationDate = (Get-Date).AddDays(-1) } }
        }
        $scriptBlockStopChild = & ([scriptblock]::Create($script:strStopChild))
        & $scriptBlockStopChild 7 (Get-Date)
        @($script:listStopped) | Should -Be @(700, 70)
    }

    It 'leaves a process alone that started before the run' {
        Mock Get-CimInstance { if ($Filter -like '*= 7') { [pscustomobject]@{ ProcessId = 71; CreationDate = (Get-Date).AddDays(-1) } } }
        $scriptBlockStopChild = & ([scriptblock]::Create($script:strStopChild))
        & $scriptBlockStopChild 7 (Get-Date)
        $script:listStopped.Count | Should -Be 0
        Should -Invoke Get-CimInstance -Times 1 -Exactly
    }

    It 'stops the children of sftmime.exe in the App-V block' {
        $strText = Get-Content -LiteralPath (Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspector.P28.AppV.ps1') -Raw
        $strText.IndexOf('& $scriptBlockStopChild $objProcess.Id') | Should -BeGreaterThan 0
        $strText.IndexOf('& $scriptBlockStopChild $objProcess.Id') | Should -BeLessThan $strText.IndexOf('$objProcess.Kill()')
    }
}

Describe 'Action log with two writers' {
    It 'writes while another window holds the file open for writing' {
        $strPath = Join-Path -Path $TestDrive -ChildPath 'Logs\two-writers.log'
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $strPath -Parent) -Force
        $objOther = New-Object -TypeName 'System.IO.FileStream' -ArgumentList $strPath, ([System.IO.FileMode]::Append), ([System.IO.FileAccess]::Write), ([System.IO.FileShare]::ReadWrite)
        try {
            $objRecord = New-DeviceInspectorActionRecord -Action 'Machine policy cycle' -ComputerName 'WS01' -DryRun $false -Succeeded $true -Outcome 'OK' -Summary 'ok' -Steps @('a')
            { Write-DeviceInspectorActionLog -Path $strPath -Result $objRecord } | Should -Not -Throw
            { Write-DeviceInspectorActionLog -Path $strPath -Result $objRecord } | Should -Not -Throw
        } finally {
            $objOther.Dispose()
        }
        @([System.IO.File]::ReadAllLines($strPath) | Where-Object { $_ -notmatch '^\s' }).Count | Should -Be 2
    }
}
