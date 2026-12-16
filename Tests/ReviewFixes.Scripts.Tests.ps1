#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'The stubs keep the test from changing the computer.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Stub functions run in the scope of the called script.')]
param ()

# The fixed shipped scripts. Every command that could change the computer is replaced by a
# function of the test, and every file and key is a temporary one. No script restarts,
# signs out or reinstalls anything.

# A stub function runs in the scope of the called script, so its state is in global variables.
AfterAll {
    Remove-Variable -Name 'diStub*' -Scope Global -ErrorAction SilentlyContinue
}

BeforeAll {
    # The script reads NativeErrorCode of a CimException, which a test cannot set.
    class DiTestNotFoundException : System.Exception { [string]$NativeErrorCode = 'NotFound'; DiTestNotFoundException([string]$m) : base($m) {} }

    $script:strScripts = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Scripts'

    function Get-ShippedScript([string]$Name) { Join-Path -Path $script:strScripts -ChildPath $Name }

    function New-OldFile([string]$Path, [int]$Days) {
        $null = New-Item -ItemType File -Path $Path -Force
        (Get-Item -LiteralPath $Path -Force).LastWriteTime = (Get-Date).AddDays(-$Days)
    }

    function New-TestKey { 'HKCU:\Software\DiReviewTest-{0}' -f [guid]::NewGuid().ToString('N') }
}

Describe 'Reinstall the client' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'DO\Reinstall the client.ps1'
    }
    BeforeEach {
        $script:strSetup = Join-Path -Path $TestDrive -ChildPath 'ccmsetup.exe'
        $global:diStubStrLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        Set-Content -LiteralPath $script:strSetup -Value 'not a program'
        $global:diStubListStart = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $global:diStubStrAnswer = 'none'
        $global:diStubStrCode = '0'
        $global:diStubStrBusy = ''
        function Get-Process { param($Name, $ErrorAction) if ($global:diStubStrBusy -and $Name -contains $global:diStubStrBusy) { 'process' } }
        function Get-Service { param($Name, $ErrorAction) if ($global:diStubStrAnswer -eq 'yes') { [pscustomobject]@{ Status = 'Running' } } }
        function Get-CimInstance { param($Namespace, $ClassName) if ($global:diStubStrAnswer -eq 'yes') { [pscustomobject]@{ ClientVersion = '5.00' } } else { throw 'invalid namespace' } }
        function Start-Sleep { param($Seconds) }
        function Start-Process { throw 'a child of the remote session ends with it' }
        function Invoke-CimMethod {
            param($ClassName, $MethodName, $Arguments)
            $global:diStubListStart.Add($Arguments.CommandLine)
            Add-Content -LiteralPath $global:diStubStrLog -Value ('CcmSetup is exiting with return code {0}' -f $global:diStubStrCode)
            [pscustomobject]@{ ReturnValue = 0 }
        }
        $script:strSetupKey = New-TestKey
        $null = New-Item -Path $script:strSetupKey -Force
        $script:hashtableCall = @{ SiteCode = 'XYZ'; ManagementPoint = 'mp01.contoso.com'; SetupPath = $script:strSetup; LogPath = $global:diStubStrLog; SetupKey = $script:strSetupKey; PollSeconds = 0 }
    }
    AfterEach {
        Remove-Item -Path $script:strSetupKey -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'changes nothing on a client that answers' {
        $global:diStubStrAnswer = 'yes'
        (& $script:strScript @script:hashtableCall) -join ' ' | Should -Match 'Nothing changed'
        $global:diStubListStart.Count | Should -Be 0
    }

    It 'starts setup once with forceinstall for a broken client and reports the return code' {
        (& $script:strScript @script:hashtableCall) -join ' ' | Should -Match 'return code 0'
        $global:diStubListStart.Count | Should -Be 1
        $global:diStubListStart[0] | Should -Match '/forceinstall'
        $global:diStubListStart[0] | Should -Not -Match '/uninstall'
    }

    It 'puts the further switches before the properties' {
        $null = & $script:strScript @script:hashtableCall -UsePkiCert -Source 'C:\client files' -SetupArgument '/logon FSP=fsp.contoso.com SMSSITECODE=AB1'
        $global:diStubListStart[0] | Should -Match '/source:"C:\\client files" /mp:mp01\.contoso\.com /forceinstall /UsePKICert /logon RESETKEYINFORMATION=TRUE FSP=fsp\.contoso\.com SMSSITECODE=AB1$'
    }

    It 'runs nothing for <Text>' -ForEach @(@{ Text = '/regtoken:abc' }, @{ Text = '/uninstall' }, @{ Text = 'plain' }) {
        { & $script:strScript @script:hashtableCall -SetupArgument $Text } | Should -Throw
        $global:diStubListStart.Count | Should -Be 0
    }

    It 'keeps the certificate switches of the last installation' {
        $null = New-ItemProperty -LiteralPath $script:strSetupKey -Name 'InitialCommandLine' -Value '"C:\ccmsetup.exe" /UsePKICert SMSSITECODE=XYZ'
        $null = New-ItemProperty -LiteralPath $script:strSetupKey -Name 'LastSuccessfulInstallParams' -Value '"/NoCRLCheck" "/mp:MP01"'
        $null = & $script:strScript @script:hashtableCall
        $global:diStubListStart[0] | Should -Match ' /forceinstall /UsePKICert /NoCRLCheck SMSSITECODE=XYZ RESETKEYINFORMATION=TRUE\z'
    }

    It 'adds no certificate switch to a client that had none' {
        $null = & $script:strScript @script:hashtableCall
        $global:diStubListStart[0] | Should -Not -Match '/UsePKICert|/NoCRLCheck'
    }

    It 'fails on a failed setup' {
        $global:diStubStrCode = '1603'
        { & $script:strScript @script:hashtableCall } | Should -Throw -ExpectedMessage '*1603*'
    }

    It 'starts nothing while setup runs, and nothing with WhatIf' {
        $global:diStubStrBusy = 'ccmsetup'
        { & $script:strScript @script:hashtableCall } | Should -Throw -ExpectedMessage '*Nothing changed*'
        $global:diStubStrBusy = ''
        $null = & $script:strScript @script:hashtableCall -WhatIf
        $global:diStubListStart.Count | Should -Be 0
    }

    It 'deletes no client folder and no identity file' {
        Get-Content -LiteralPath $script:strScript -Raw | Should -Not -Match 'Remove-Item|SMSCFG'
    }
}

Describe 'Delete temporary files of all users' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'FIX\Delete temporary files of all users.ps1'
    }
    BeforeEach {
        $script:strBase = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $script:strRoot = Join-Path -Path $script:strBase -ChildPath 'root'
        $script:strOutside = Join-Path -Path $script:strBase -ChildPath 'outside'
        New-OldFile (Join-Path -Path $script:strOutside -ChildPath 'precious.txt') 90
        $script:listLink = New-Object -TypeName 'System.Collections.Generic.List[string]'
        function New-TestLink([string]$Path) {
            $null = New-Item -ItemType Directory -Path (Split-Path -Path $Path -Parent) -Force
            $null = New-Item -ItemType Junction -Path $Path -Value $script:strOutside
            $script:listLink.Add($Path)
        }
    }
    AfterEach {
        foreach ($strLink in $script:listLink) {
            if (Test-Path -LiteralPath $strLink) { [System.IO.Directory]::Delete($strLink) }
        }
    }

    It 'never goes through a junction, nested or as the folder itself' {
        New-TestLink (Join-Path -Path $script:strRoot -ChildPath 'Users\u1\AppData\Local\Temp\a\link')
        New-TestLink (Join-Path -Path $script:strRoot -ChildPath 'Users\u2\AppData\Local\Temp')
        New-TestLink (Join-Path -Path $script:strRoot -ChildPath '$Recycle.Bin\S-1-5-21-9')
        $null = & $script:strScript -Root $script:strRoot -OlderThanDays 0
        Join-Path -Path $script:strOutside -ChildPath 'precious.txt' | Should -Exist
    }

    It 'keeps new files, repair backups and new recycle bin entries' {
        $strTemp = Join-Path -Path $script:strRoot -ChildPath 'Windows\Temp'
        $strBin = Join-Path -Path $script:strRoot -ChildPath '$Recycle.Bin\S-1-5-21-1'
        New-OldFile (Join-Path -Path $strTemp -ChildPath 'old.tmp') 30
        New-OldFile (Join-Path -Path $strTemp -ChildPath 'new.tmp') 1
        New-OldFile (Join-Path -Path $strTemp -ChildPath 'DeviceInspector-wmi-1.rec') 90
        New-OldFile (Join-Path -Path $strTemp -ChildPath 'DeviceInspector-certificates\a.cer') 90
        New-OldFile (Join-Path -Path $strBin -ChildPath '$IAAA.txt') 30
        New-OldFile (Join-Path -Path $strBin -ChildPath '$RAAA.txt') 200
        New-OldFile (Join-Path -Path $strBin -ChildPath '$IBBB.txt') 1
        New-OldFile (Join-Path -Path $strBin -ChildPath '$RBBB.txt') 200
        $null = & $script:strScript -Root $script:strRoot
        Join-Path -Path $strTemp -ChildPath 'old.tmp' | Should -Not -Exist
        Join-Path -Path $strBin -ChildPath '$RAAA.txt' | Should -Not -Exist
        foreach ($strKept in 'new.tmp', 'DeviceInspector-wmi-1.rec', 'DeviceInspector-certificates\a.cer') { Join-Path -Path $strTemp -ChildPath $strKept | Should -Exist }
        Join-Path -Path $strBin -ChildPath '$RBBB.txt' | Should -Exist
    }
}

Describe 'Correct the IsCacheCopyNeeded error' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'FIX\Correct the IsCacheCopyNeeded error.ps1'
    }
    BeforeEach {
        $global:diStubIntQuery = 0
        $global:diStubStrLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        $script:strKey = New-TestKey
        function Get-CimInstance { param($Namespace, $ClassName, $Filter) $global:diStubIntQuery++ }
    }

    It 'does nothing when the log has no error' {
        Set-Content -LiteralPath $global:diStubStrLog -Value 'fine'
        $null = & $script:strScript -LogPath $global:diStubStrLog -KeyPath $script:strKey -InstallUpdates -NoServiceRestart
        $global:diStubIntQuery | Should -Be 0
    }

    It 'installs updates only when asked' {
        Set-Content -LiteralPath $global:diStubStrLog -Value 'IsCacheCopyNeeded failed'
        $null = & $script:strScript -LogPath $global:diStubStrLog -KeyPath $script:strKey -NoServiceRestart
        $global:diStubIntQuery | Should -Be 0
        $null = & $script:strScript -LogPath $global:diStubStrLog -KeyPath $script:strKey -NoServiceRestart -InstallUpdates
        $global:diStubIntQuery | Should -Be 1
    }
}

Describe 'Cancel pending restart' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'DO\Cancel pending restart.ps1'
    }
    BeforeEach {
        $script:strKey = New-TestKey
        $null = New-Item -Path $script:strKey -Force
        $global:diStubIntRestart = 0
        $global:diStubIntExit = 1116
        function shutdown.exe { cmd.exe /c ('echo no shutdown in progress 1>&2 & exit {0}' -f $global:diStubIntExit) }
        function Restart-Service { param($Name, [switch]$Force) $global:diStubIntRestart++ }
    }
    AfterEach {
        Remove-Item -Path $script:strKey -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'restarts the service when no shutdown counts down' {
        $arrOut = & $script:strScript -RebootKey $script:strKey -UpdateRebootKey "$($script:strKey)-none"
        $arrOut -join ' ' | Should -Match 'No shutdown counts down'
        $global:diStubIntRestart | Should -Be 1
    }

    It 'restarts the service and then reports another failure of shutdown' {
        $global:diStubIntExit = 5
        { & $script:strScript -RebootKey $script:strKey -UpdateRebootKey "$($script:strKey)-none" } | Should -Throw -ExpectedMessage '*exit code 5*'
        $global:diStubIntRestart | Should -Be 1
    }
}

Describe 'Reset the restart countdown' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'DO\Reset the restart countdown.ps1'
    }

    It 'needs a number of minutes above zero' {
        $objAttribute = (Get-Command -Name $script:strScript).Parameters['Minutes'].Attributes
        ($objAttribute | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] }).Mandatory | Should -BeTrue
        { & $script:strScript -Minutes 0 -RebootKey 'HKCU:\Software\DiReviewTest-none' -NoServiceRestart } | Should -Throw
    }

    It 'creates no deadline when the key holds none: <Script>' -ForEach @(
        @{ Script = 'DO\Reset the restart countdown.ps1'; Argument = @{ Minutes = 30 } }
        @{ Script = 'DO\Make pending restart not forced.ps1'; Argument = @{} }
    ) {
        $strKey = New-TestKey
        try {
            $null = New-Item -Path $strKey -Force
            $strOutput = & (Get-ShippedScript $Script) @Argument -RebootKey $strKey -NoServiceRestart
            $strOutput | Should -BeLike '*Nothing changed.'
            (Get-Item -LiteralPath $strKey).Property | Should -Not -Contain 'RebootBy'
        } finally {
            Remove-Item -Path $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'tells the operator to restart the service when the deadline is already 0' {
        $strKey = New-TestKey
        try {
            $null = New-Item -Path $strKey -Force
            $null = New-ItemProperty -Path $strKey -Name 'RebootBy' -Value ([int64]0) -PropertyType QWord
            $strOutput = & (Get-ShippedScript 'DO\Make pending restart not forced.ps1') -RebootKey $strKey -NoServiceRestart
            $strOutput | Should -BeLike '*restart the SMS Agent Host service.'
        } finally {
            Remove-Item -Path $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'does not start the user policy schedule and reports a schedule that the client does not have' {
        Mock Get-CimInstance { [pscustomobject]@{ ClientVersion = '5.00' } }
        $global:diStubListSchedule = New-Object -TypeName 'System.Collections.Generic.List[string]'
        Mock Invoke-CimMethod {
            $global:diStubListSchedule.Add($Arguments.sScheduleID)
            if ($Arguments.sScheduleID -like '*123}') {
                throw [DiTestNotFoundException]::new('Not found')
            }
        }
        $arrOut = & (Get-ShippedScript 'DO\Start application deployment evaluation.ps1') 2>&1
        $global:diStubListSchedule -join ' ' | Should -Not -Match '122}'
        $arrOut -join ' ' | Should -Match 'no schedule for Application global evaluation'
        @($arrOut | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 0
        Remove-Variable -Name diStubListSchedule -Scope Global
    }

    It 'sets the restart time in the future' {
        $strKey = New-TestKey
        try {
            $null = New-Item -Path $strKey -Force
            $null = New-ItemProperty -LiteralPath $strKey -Name 'RebootBy' -Value 1 -PropertyType QWord
            $null = & $script:strScript -Minutes 30 -RebootKey $strKey -NoServiceRestart
            (Get-ItemProperty -LiteralPath $strKey).RebootBy | Should -BeGreaterThan ([int64]([datetime]::UtcNow - [datetime]'1970-01-01').TotalSeconds + 1500)
        } finally {
            Remove-Item -Path $strKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Correct a temporary profile' {
    BeforeAll {
        $script:strScript = Get-ShippedScript 'FIX\Correct a temporary profile.ps1'
    }
    BeforeEach {
        $script:strKey = New-TestKey
        $script:strHive = New-TestKey
        $null = New-Item -Path "$($script:strKey)\S-1-5-21-1" -Force
        $null = New-Item -Path "$($script:strKey)\S-1-5-21-1.bak" -Force
        $null = New-ItemProperty -LiteralPath "$($script:strKey)\S-1-5-21-1.bak" -Name 'ProfileImagePath' -Value 'C:\Users\u1'
    }
    AfterEach {
        Remove-Item -Path $script:strKey, $script:strHive -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'keeps a healthy profile' {
        $null = New-ItemProperty -LiteralPath "$($script:strKey)\S-1-5-21-1" -Name 'ProfileImagePath' -Value 'C:\Users\u1.new'
        $null = & $script:strScript -ProfileListPath $script:strKey -UserHivePath $script:strHive
        "$($script:strKey)\S-1-5-21-1.bak" | Should -Exist
        @(Get-ChildItem -LiteralPath $script:strKey).Count | Should -Be 2
    }

    It 'keeps the keys of a loaded profile' {
        $null = New-ItemProperty -LiteralPath "$($script:strKey)\S-1-5-21-1" -Name 'ProfileImagePath' -Value 'C:\Users\TEMP'
        $null = New-Item -Path "$($script:strHive)\S-1-5-21-1" -Force
        $null = & $script:strScript -ProfileListPath $script:strKey -UserHivePath $script:strHive
        "$($script:strKey)\S-1-5-21-1.bak" | Should -Exist
    }

    It 'restores the profile of a temporary profile folder' {
        $null = New-ItemProperty -LiteralPath "$($script:strKey)\S-1-5-21-1" -Name 'ProfileImagePath' -Value 'C:\Users\TEMP.CONTOSO.000'
        $null = & $script:strScript -ProfileListPath $script:strKey -UserHivePath $script:strHive
        (Get-ItemProperty -LiteralPath "$($script:strKey)\S-1-5-21-1").ProfileImagePath | Should -Be 'C:\Users\u1'
    }
}

Describe 'Sign out, Wake On LAN and native failures' {
    It 'finds the sessions by their shell and signs out nothing with WhatIf' {
        function Get-Process { param($Name, $ErrorAction) foreach ($intId in 2, 2, 3) { [pscustomobject]@{ SessionId = $intId } } }
        function logoff.exe { throw 'must not run' }
        (& (Get-ShippedScript 'DO\Sign out all users.ps1') -WhatIf) -join ' ' | Should -Be 'User sessions: 2.'
    }

    It 'enables Wake On LAN without a restart of the adapter' {
        $global:diStubBoolNoRestart = $false
        function Get-NetAdapter { param([switch]$Physical) [pscustomobject]@{ Name = 'Test' } }
        function Get-NetAdapterPowerManagement { param($Name, $ErrorAction) [pscustomobject]@{ WakeOnMagicPacket = 'Disabled' } }
        function Set-NetAdapterPowerManagement { param($Name, $WakeOnMagicPacket, [switch]$NoRestart) $global:diStubBoolNoRestart = $NoRestart.IsPresent }
        $null = & (Get-ShippedScript 'DO\Enable Wake On LAN.ps1')
        $global:diStubBoolNoRestart | Should -BeTrue
    }

    It 'fails when gpupdate fails' {
        function gpupdate.exe { cmd.exe /c 'exit 1' }
        { & (Get-ShippedScript 'DO\Apply Group Policy.ps1') } | Should -Throw -ExpectedMessage '*exit code 1*'
    }

    It 'checks the exit code in <_>' -ForEach @(
        'DO\Apply Group Policy.ps1', 'DO\Remove expired certificates and apply Group Policy.ps1', 'FIX\Repair WMI.ps1', 'DO\Restart the device now.ps1',
        'DO\Notify user of restart.ps1', 'DO\Notify user of updates.ps1', 'DO\Sign out all users.ps1', 'DO\Cancel pending restart.ps1'
    ) {
        Get-Content -LiteralPath (Get-ShippedScript $_) -Raw | Should -Match '\$LASTEXITCODE'
    }

    It 'marks the destructive scripts in the catalog' {
        $arrEntry = (Get-Content -LiteralPath (Get-ShippedScript 'catalog.json') -Raw | ConvertFrom-Json).scripts
        foreach ($strPath in 'DO/Reinstall the client.ps1', 'DO/Sign out all users.ps1', 'DO/Reset the restart countdown.ps1', 'FIX/Delete temporary files of all users.ps1',
            'FIX/Correct a temporary profile.ps1', 'FIX/Correct the IsCacheCopyNeeded error.ps1',
            'DO/Reset the client identity.ps1', 'DO/Restart client setup.ps1') {
            ($arrEntry | Where-Object path -EQ $strPath).disruptive | Should -BeTrue -Because $strPath
        }
    }
}
