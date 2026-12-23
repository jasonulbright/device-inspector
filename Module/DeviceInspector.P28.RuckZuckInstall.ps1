Set-StrictMode -Version Latest

# Installs a catalog package on a device with the RuckZuck command line client, RZGet.exe, that an
# administrator put on that device. Dot-source this file in the module after DeviceInspectorActions.ps1:
# it uses New-DeviceInspectorActionRecord and Invoke-ActionOnDevice. This tool never downloads RZGet.exe,
# never reads a package script from the service and never runs service text. The device runs the client,
# which talks to the service itself. The tool sends the application name, the vendor and the version
# to the client and nothing else. No secret and no device data goes into the command line. A client
# without a valid Authenticode signature is refused. Before and after the run, the device is read for the
# product in its uninstall keys; this read changes nothing.

#region Remote script blocks

# Runs on the device. Finds the client, checks its signature and runs the install.
$script:scriptBlockRuckZuckInstall = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ProductName,
        [Parameter(Mandatory = $false)][string]$Manufacturer = '',
        [Parameter(Mandatory = $false)][string]$ProductVersion = '',
        [Parameter(Mandatory = $false)][int]$TimeoutSecond = 1800,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$SignerSubject = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strTemp = ''
    # Stops the processes that a process started after this run began, children first. The time test skips a
    # process that has the id of a parent only by reuse.
    $scriptBlockStopChild = {
        param([int]$ParentId, [datetime]$Since)
        foreach ($objChild in @(Get-CimInstance -ClassName 'Win32_Process' -Filter ('ParentProcessId = {0}' -f $ParentId) -ErrorAction SilentlyContinue)) {
            if ($objChild.CreationDate -ge $Since) {
                & $scriptBlockStopChild $objChild.ProcessId $Since
                Stop-Process -Id $objChild.ProcessId -Force -ErrorAction SilentlyContinue
            }
        }
    }
    # A read-only look at the uninstall keys of the device for a product with this name. It starts no program.
    $scriptBlockDetect = {
        param([string]$Name)
        # The name alone or the name and a space: Git matches Git and Git for Windows, not GitHub Desktop.
        $strEscaped = [System.Management.Automation.WildcardPattern]::Escape($Name)
        $strPatternSpace = '{0} *' -f $strEscaped
        $arrVersion = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($strKey in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
            foreach ($objEntry in @(Get-ItemProperty -Path $strKey -ErrorAction SilentlyContinue)) {
                $objName = $objEntry.PSObject.Properties['DisplayName']
                if ($null -ne $objName -and ([string]$objName.Value -like $strEscaped -or [string]$objName.Value -like $strPatternSpace)) {
                    $objVersion = $objEntry.PSObject.Properties['DisplayVersion']
                    $strVersion = if ($null -ne $objVersion) { [string]$objVersion.Value } else { '' }
                    $arrVersion.Add($(if ($strVersion) { $strVersion } else { 'not recorded' }))
                }
            }
        }
        , @($arrVersion)
    }
    try {
        # A value that ends in a backslash would turn the closing quote of the argument into a literal quote.
        $strPattern = '^[^"\x00-\x1F]{0,128}(?<!\\)\z'
        if ($ProductName -notmatch '^[^"\x00-\x1F]{1,128}(?<!\\)\z' -or $Manufacturer -notmatch $strPattern -or $ProductVersion -notmatch $strPattern) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'A name, a vendor or a version has a character that is not allowed. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $strProgram = ''
        $arrCandidate = @()
        foreach ($strRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
            if ($strRoot) {
                $arrCandidate += Join-Path -Path $strRoot -ChildPath 'RuckZuck\RZGet.exe'
                $arrCandidate += Join-Path -Path $strRoot -ChildPath 'RZGet\RZGet.exe'
            }
        }
        foreach ($strCandidate in $arrCandidate) {
            if (Test-Path -LiteralPath $strCandidate -PathType Leaf) { $strProgram = $strCandidate; break }
        }
        if (-not $strProgram) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'RZGet.exe of RuckZuck is not on the device. Put it in the RuckZuck folder of Program Files. Nothing ran.'; Steps = @($listStep); Detail = @() }
        }
        $objSignature = Get-AuthenticodeSignature -LiteralPath $strProgram
        if ($objSignature.Status -ne 'Valid') {
            $listDetail.Add(('Signature of {0}: {1}' -f $strProgram, $objSignature.Status))
            return [pscustomobject]@{ Succeeded = $false; Summary = 'RZGet.exe on the device has no valid signature. Nothing ran.'; Steps = @($listStep); Detail = @($listDetail) }
        }
        # A signer text, when the caller gives one, must be part of the signer subject. Without it any valid signer is accepted.
        if ($SignerSubject -and $objSignature.SignerCertificate.Subject.IndexOf($SignerSubject, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
            $listDetail.Add(('Signer of {0}: {1}' -f $strProgram, $objSignature.SignerCertificate.Subject))
            return [pscustomobject]@{ Succeeded = $false; Summary = 'RZGet.exe on the device is not signed by the wanted signer. Nothing ran.'; Steps = @($listStep); Detail = @($listDetail) }
        }
        $listStep.Add(('Found {0}, signed by {1}.' -f $strProgram, $objSignature.SignerCertificate.Subject))
        $strArgument = 'install --name "{0}"' -f $ProductName
        if ($Manufacturer) { $strArgument = '{0} --vendor "{1}"' -f $strArgument, $Manufacturer }
        if ($ProductVersion) { $strArgument = '{0} --version "{1}"' -f $strArgument, $ProductVersion }
        $arrBefore = @(& $scriptBlockDetect $ProductName)[0]
        if (@($arrBefore).Count -gt 0) {
            $listStep.Add(('Detection before: found on the device, version {0}.' -f ((@($arrBefore) | Select-Object -Unique) -join ', ')))
        } else {
            $listStep.Add('Detection before: not found in the uninstall keys of the device.')
        }
        $boolPresent = [bool]($ProductVersion -and @($arrBefore) -contains $ProductVersion)
        if ($DryRun) {
            if ($boolPresent) { $listStep.Add('The wanted version is on the device already. A real run starts nothing.') }
            $listStep.Add(('Dry run: would start "{0}" {1}.' -f $strProgram, $strArgument))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client is on the device and signed. Nothing was installed.'; Steps = @($listStep); Detail = @() }
        }
        if ($boolPresent) {
            return [pscustomobject]@{ Succeeded = $true; Summary = ('{0} {1} is on the device already. Nothing ran.' -f $ProductName, $ProductVersion); Steps = @($listStep); Detail = @() }
        }
        $strTemp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath ('rzget-{0}.txt' -f [guid]::NewGuid().ToString('N'))
        $dtmStart = (Get-Date).AddSeconds(-1)
        $objProcess = Start-Process -FilePath $strProgram -ArgumentList $strArgument -WindowStyle Hidden -PassThru -RedirectStandardOutput $strTemp
        $null = $objProcess.Handle
        $listStep.Add(('Started the client, process {0}.' -f $objProcess.Id))
        if (-not $objProcess.WaitForExit($TimeoutSecond * 1000)) {
            & $scriptBlockStopChild $objProcess.Id $dtmStart
            $objProcess.Kill()
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The client did not end within {0} seconds. The process and the installers that it started were stopped.' -f $TimeoutSecond); Steps = @($listStep); Detail = @() }
        }
        $intExit = $objProcess.ExitCode
        if (Test-Path -LiteralPath $strTemp -PathType Leaf) {
            $strTail = (@(Get-Content -LiteralPath $strTemp -Tail 20) -join ' | ')
            if ($strTail.Length -gt 1500) { $strTail = $strTail.Substring($strTail.Length - 1500) }
            $listDetail.Add(('Output tail: {0}' -f $strTail))
        }
        $listStep.Add(('The client ended with exit code {0}.' -f $intExit))
        if ($intExit -ne 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The client failed with exit code {0}.' -f $intExit); Steps = @($listStep); Detail = @($listDetail) }
        }
        $arrAfter = @(& $scriptBlockDetect $ProductName)[0]
        if (@($arrAfter).Count -eq 0) {
            $listStep.Add('Detection after: not found in the uninstall keys of the device.')
            return [pscustomobject]@{ Succeeded = $true; Summary = ('The client ended with exit code 0, but {0} is not in the uninstall keys by this name. Check the device.' -f $ProductName); Steps = @($listStep); Detail = @($listDetail) }
        }
        $listStep.Add(('Detection after: found, version {0}.' -f ((@($arrAfter) | Select-Object -Unique) -join ', ')))
        [pscustomobject]@{ Succeeded = $true; Summary = ('The client ended with exit code 0 and {0} is on the device.' -f $ProductName); Steps = @($listStep); Detail = @($listDetail) }
    } catch {
        $listDetail.Add([string]$_.Exception.Message)
        [pscustomobject]@{ Succeeded = $false; Summary = 'The install failed. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    } finally {
        if ($strTemp -and (Test-Path -LiteralPath $strTemp)) { Remove-Item -LiteralPath $strTemp -Force -ErrorAction SilentlyContinue }
    }
}

#endregion Remote script blocks

#region Public functions

function Install-DeviceInspectorRuckZuckPackage {
    # .SYNOPSIS
    # Installs a RuckZuck catalog package on a device with the RuckZuck client of that device.
    #
    # .DESCRIPTION
    # The device runs RZGet.exe, which an administrator put in the RuckZuck folder of Program
    # Files. The function checks the Authenticode signature of that file first and refuses an
    # unsigned or changed file. The command line holds the product name, the vendor and the
    # version of the catalog entry. It holds no secret and no device data. The function never
    # downloads the client and never runs text from the service. The window asks for a
    # confirmation that names the product and the device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ProductName
    # The product name of the catalog entry.
    #
    # .PARAMETER Manufacturer
    # The vendor of the catalog entry.
    #
    # .PARAMETER ProductVersion
    # The version of the catalog entry. Empty means the version that the client picks.
    #
    # .PARAMETER SignerSubject
    # Optional. Text that the signer subject of RZGet.exe must contain. Empty accepts any valid signer.
    #
    # .PARAMETER DryRun
    # Check the client and its signature and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Install-DeviceInspectorRuckZuckPackage -ComputerName 'WS01' -ProductName '7-Zip' -DryRun
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261222.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][string]$ProductName,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Manufacturer = '',
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$ProductVersion = '',
        [Parameter(Mandatory = $false)][ValidatePattern('^[^\x00-\x1F]{0,256}\z')][string]$SignerSubject = '',
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Install RuckZuck package'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockRuckZuckInstall
            ArgumentList = @($ProductName, $Manufacturer, $ProductVersion)
            DryRun       = $DryRun
        }
        if ($SignerSubject) {
            # The fourth block parameter is the time limit in seconds, the fifth is the wanted signer text.
            $hashtableAction['ArgumentList'] = @($ProductName, $Manufacturer, $ProductVersion, 1800, $SignerSubject)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
