#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# The script store, the script libraries and the script run. No test reaches a device:
# the job starter is mocked with local jobs or refuses the call.

BeforeAll {
    $script:strRepo = Split-Path -Path $PSScriptRoot -Parent
    foreach ($strFile in 'DeviceInspectorActions.ps1', 'DeviceInspector.P22.ScriptStore.ps1', 'DeviceInspector.P22.ScriptLibrary.ps1', 'DeviceInspector.P22.ScriptRun.ps1') {
        . (Join-Path -Path $script:strRepo -ChildPath ('Module\' + $strFile))
    }

    function New-TestLibraryScript([string]$Name, [string]$Text) {
        $strFolder = Join-Path -Path $TestDrive -ChildPath 'user'
        $null = New-Item -ItemType Directory -Path $strFolder -Force
        Set-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath "$Name.ps1") -Value $Text -Encoding Ascii
        Get-DeviceInspectorScriptLibrary -Tier User -ScriptPath $strFolder | Where-Object { $_.Name -eq $Name }
    }
}

Describe 'Saved scripts' {
    BeforeEach {
        $script:strStore = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '\scripts.json')
    }

    It 'saves, replaces by name, duplicates and deletes' {
        $null = Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'Get-Date'
        $null = Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'Get-Host'
        @(Get-DeviceInspectorSavedScript -Path $script:strStore).Count | Should -Be 1
        (Get-DeviceInspectorSavedScript -Path $script:strStore -Name 'One').Text | Should -Be 'Get-Host'
        (Copy-DeviceInspectorSavedScript -Path $script:strStore -Name 'One').Name | Should -Be 'One (copy)'
        (Copy-DeviceInspectorSavedScript -Path $script:strStore -Name 'One').Name | Should -Be 'One (copy 2)'
        Remove-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' | Should -BeTrue
        Remove-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' | Should -BeFalse
        @(Get-DeviceInspectorSavedScript -Path $script:strStore).Count | Should -Be 2
    }

    It 'keeps the last run time when the script is saved again' {
        $null = Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'a'
        Set-DeviceInspectorSavedScriptRun -Path $script:strStore -Name 'One'
        (Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'b').LastRun | Should -Not -BeNullOrEmpty
    }

    It 'does not replace a file that cannot be read' {
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $script:strStore -Parent) -Force
        Set-Content -LiteralPath $script:strStore -Value '{ broken'
        { Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'a' } | Should -Throw
        Get-Content -LiteralPath $script:strStore -Raw | Should -Match 'broken'
    }

    It 'exports to a new .ps1 file only' {
        $null = Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'Get-Date'
        $strOut = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.ps1')
        Export-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Destination $strOut | Should -Be $strOut
        Get-Content -LiteralPath $strOut -Raw | Should -Be 'Get-Date'
        { Export-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Destination $strOut } | Should -Throw
    }

    It 'replaces the text by length and hash in the clipboard JSON' {
        $objScript = Save-DeviceInspectorSavedScript -Path $script:strStore -Name 'One' -Text 'MarkerText-123'
        $strJson = ConvertTo-DeviceInspectorSavedScriptJson -Script $objScript
        $strJson | Should -Not -Match 'MarkerText'
        ($strJson | ConvertFrom-Json).TextLength | Should -Be 14
        ($strJson | ConvertFrom-Json).TextSha256 | Should -Match '^[0-9A-F]{64}$'
    }
}

Describe 'Script libraries' {
    It 'lists sub-folders and marks the signature status' {
        $strFolder = Join-Path -Path $TestDrive -ChildPath 'tree'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $strFolder -ChildPath 'Sub') -Force
        Set-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath 'Sub\b.ps1') -Value 'Get-Date'
        Set-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath 'a.ps1') -Value 'Get-Host'
        Set-Content -LiteralPath (Join-Path -Path $strFolder -ChildPath 'note.txt') -Value '3'
        $arrScript = @(Get-DeviceInspectorScriptLibrary -Tier User -ScriptPath $strFolder)
        $arrScript.Name | Sort-Object | Should -Be @('a', 'b')
        ($arrScript | Where-Object Name -EQ 'b').Folder | Should -Be 'Sub'
        $arrScript.Status | Sort-Object -Unique | Should -Be 'NotSigned'
    }

    It 'returns the preview only while the file is unchanged' {
        $objScript = New-TestLibraryScript -Name 'preview' -Text "'first'"
        Get-DeviceInspectorScriptPreview -Script $objScript | Should -Match 'first'
        Set-Content -LiteralPath $objScript.FullPath -Value "'second'"
        { Get-DeviceInspectorScriptPreview -Script $objScript } | Should -Throw
    }

    It 'refuses a file that changed after it was chosen' {
        $objScript = New-TestLibraryScript -Name 'changed' -Text "'first'"
        Set-Content -LiteralPath $objScript.FullPath -Value "'other'"
        $objCheck = Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)
        $objCheck.Allowed | Should -BeFalse
        $objCheck.Reason | Should -Match 'changed'
        $objCheck.Text | Should -BeNullOrEmpty
    }

    It 'refuses a file outside its library folder' {
        $objScript = New-TestLibraryScript -Name 'outside' -Text "'x'"
        $objScript.Root = Join-Path -Path $TestDrive -ChildPath 'elsewhere'
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)).Reason | Should -Match 'library folder'
    }

    It 'does not accept a shipped mark for a file outside the shipped folder' {
        $objScript = New-TestLibraryScript -Name 'fake' -Text "'x'"
        $objScript.Tier = 'Shipped'
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy)).Allowed | Should -BeFalse
    }

    It 'applies the policy to signature status <Status>' -ForEach @(
        @{ Status = 'NotSigned'; Unsigned = $false; Any = $false; Allowed = $false }
        @{ Status = 'NotSigned'; Unsigned = $true; Any = $false; Allowed = $true }
        @{ Status = 'Valid'; Unsigned = $false; Any = $false; Allowed = $false }
        @{ Status = 'Valid'; Unsigned = $false; Any = $true; Allowed = $true }
        @{ Status = 'HashMismatch'; Unsigned = $true; Any = $true; Allowed = $false }
        @{ Status = 'NotTrusted'; Unsigned = $true; Any = $true; Allowed = $false }
        @{ Status = 'UnknownError'; Unsigned = $true; Any = $true; Allowed = $false }
    ) {
        $script:strMockStatus = $Status
        Mock Get-DeviceInspectorSignatureInfo { [pscustomobject]@{ Status = $script:strMockStatus; Signer = 'CN=x'; SignerThumbprint = ('A' * 40) } }
        $objScript = New-TestLibraryScript -Name 'policy' -Text "'x'"
        $objPolicy = New-DeviceInspectorScriptPolicy -AllowUnsigned:$Unsigned -TrustAnySigner:$Any
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy $objPolicy).Allowed | Should -Be $Allowed
    }

    It 'accepts a listed signer thumbprint' {
        Mock Get-DeviceInspectorSignatureInfo { [pscustomobject]@{ Status = 'Valid'; Signer = 'CN=x'; SignerThumbprint = ('A' * 40) } }
        $objScript = New-TestLibraryScript -Name 'signer' -Text "'x'"
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -SignerThumbprint ('A' * 40))).Allowed | Should -BeTrue
    }

    It 'needs a signature for more than one device' {
        $objScript = New-TestLibraryScript -Name 'multi' -Text "'x'"
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned) -MultiDevice).Allowed | Should -BeFalse
    }

    It 'checks editor text against its hash and the signing setting' {
        $objScript = New-DeviceInspectorEditorScript -Name 'e' -Text 'Get-Date'
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy)).Allowed | Should -BeFalse
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)).Allowed | Should -BeTrue
        $objScript.Text = 'Get-Host'
        (Test-DeviceInspectorScriptRun -Script $objScript -Policy (New-DeviceInspectorScriptPolicy -AllowUnsigned)).Allowed | Should -BeFalse
    }

    It 'does not create the organization folder' {
        Mock Get-DeviceInspectorScriptFolder { Join-Path -Path $TestDrive -ChildPath 'no-org' }
        Mock Start-Process { }
        (Open-DeviceInspectorScriptFolder -Tier Org).Opened | Should -BeFalse
        Should -Invoke Start-Process -Times 0 -Exactly
        (Open-DeviceInspectorScriptFolder -Tier User).Opened | Should -BeTrue
        Should -Invoke Start-Process -Times 1 -Exactly
    }
}

Describe 'Secrets and host lists' {
    It 'removes the value from "<Text>"' -ForEach @(
        @{ Text = 'password=Hunter2abc' }
        @{ Text = 'Pwd: "Hunter2abc def"' }
        @{ Text = '{"client_secret": "Hunter2abc"}' }
        @{ Text = 'Authorization: Bearer Hunter2abcHunter2abc' }
        @{ Text = 'https://user:Hunter2abc@server/path' }
        @{ Text = "-----BEGIN RSA PRIVATE KEY-----`nHunter2abc`n-----END RSA PRIVATE KEY-----" }
    ) {
        Protect-DeviceInspectorScriptText -Text $Text | Should -Not -Match 'Hunter2abc'
    }

    It 'reads one host for each line, without duplicates, and applies the batch limit' {
        $objList = ConvertFrom-DeviceInspectorHostList -Text "WS01`r`n ws01 `n`nWS02`nbad name`nWS03" -BatchLimit 2
        $objList.Targets | Should -Be @('WS01', 'WS02', 'WS03')
        $objList.Invalid | Should -Be @('bad name')
        $objList.OverLimit | Should -BeTrue
    }
}

Describe 'Script run' {
    BeforeEach {
        $script:strLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        $script:objPolicy = New-DeviceInspectorScriptPolicy -AllowUnsigned
        # A local job stands in for the remote job.
        Mock Start-DeviceInspectorScriptJob { Start-Job -ScriptBlock $script:scriptBlockP22Remote -ArgumentList $Text, $Parameter }
    }

    It 'lists the targets in a dry run and starts nothing' {
        $objScript = New-DeviceInspectorEditorScript -Name 'dry' -Text "'x'"
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -DryRun -LogPath $script:strLog
        $objRun.Results.Status | Should -Be 'Planned'
        $objRun.Results.ComputerName | Should -Be 'WS01'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
        Get-Content -LiteralPath $script:strLog -Raw | Should -Match 'DRY RUN'
    }

    It 'starts nothing when the file changed' {
        $objScript = New-TestLibraryScript -Name 'stale' -Text "'x'"
        Set-Content -LiteralPath $objScript.FullPath -Value "'y'"
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy
        $objRun.Allowed | Should -BeFalse
        $objRun.Results.Status | Should -Be 'Blocked'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }

    It 'returns output without secrets and keeps output, text and parameters out of the log' {
        $objScript = New-DeviceInspectorEditorScript -Name 'out' -Text 'param($Word) "seen $Word password=Hunter2abc"'
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -Parameter @{ Word = 'ParameterMarker' } -LogPath $script:strLog
        $objRun.Results.Status | Should -Be 'Succeeded'
        $objRun.Results.Output | Should -Be 'seen ParameterMarker password=***'
        $strLogText = Get-Content -LiteralPath $script:strLog -Raw
        $strLogText | Should -Match 'STARTED'
        $strLogText | Should -Match 'WS01: Succeeded'
        $strLogText | Should -Not -Match 'Hunter2abc|ParameterMarker|seen '
    }

    It 'puts warnings and host messages in the output' {
        $objScript = New-DeviceInspectorEditorScript -Name 'streams' -Text "Write-Warning 'careful'; Write-Host 'shown'"
        $strOutput = (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy).Results.Output
        $strOutput | Should -Match 'careful'
        $strOutput | Should -Match 'shown'
    }

    It 'marks a run with errors and a run that throws' {
        $objScript = New-DeviceInspectorEditorScript -Name 'err' -Text "Write-Error 'soft'; 'done'"
        (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy).Results.Status | Should -Be 'CompletedWithErrors'
        $objScript = New-DeviceInspectorEditorScript -Name 'throw' -Text "throw 'hard'"
        $objRow = (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy).Results
        $objRow.Status | Should -Be 'Failed'
        $objRow.Errors | Should -Match 'hard'
    }

    It 'ends a device over the time limit and keeps partial output' {
        $objScript = New-DeviceInspectorEditorScript -Name 'slow' -Text "'early'; Start-Sleep -Seconds 60"
        $objRow = (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy $script:objPolicy -TimeoutSeconds 8).Results
        $objRow.Status | Should -Be 'TimedOut'
        $objRow.Output | Should -Be 'early'
    }

    It 'runs a shipped script on several devices and reports each row' {
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Shipped | Where-Object { $_.RelativePath -eq 'Get PowerShell version.ps1' }
        $script:listSeen = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01', 'WS02', 'WS03' -Policy (New-DeviceInspectorScriptPolicy) -ThrottleLimit 2 -OnResult { param($r) $script:listSeen.Add($r.ComputerName) }
        @($objRun.Results).Count | Should -Be 3
        @($objRun.Results | Where-Object Status -EQ 'Succeeded').Count | Should -Be 3
        $script:listSeen.Count | Should -Be 3
    }

    It 'cancels the devices that did not finish' {
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Shipped | Where-Object { $_.RelativePath -eq 'Get PowerShell version.ps1' }
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01', 'WS02' -Policy (New-DeviceInspectorScriptPolicy) -ShouldCancel { $true }
        $objRun.Results.Status | Sort-Object -Unique | Should -Be 'Cancelled'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }

    It 'refuses a list over the batch limit' {
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Shipped | Select-Object -First 1
        $objRun = Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01', 'WS02' -Policy (New-DeviceInspectorScriptPolicy) -BatchLimit 1
        $objRun.Allowed | Should -BeFalse
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }

    It 'needs a confirmation for a disruptive script, and not for its dry run' {
        $objScript = Get-DeviceInspectorScriptLibrary -Tier Shipped | Where-Object { $_.Name -eq 'Restart the device now' }
        (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy (New-DeviceInspectorScriptPolicy)).Allowed | Should -BeFalse
        (Invoke-DeviceInspectorScript -Script $objScript -ComputerName 'WS01' -Policy (New-DeviceInspectorScriptPolicy) -DryRun).Results.Status | Should -Be 'Planned'
        Get-DeviceInspectorScriptConfirmText -Script $objScript -ComputerName 'WS01', 'WS02' | Should -Match '2 devices.*restart'
        Should -Invoke Start-DeviceInspectorScriptJob -Times 0 -Exactly
    }
}
